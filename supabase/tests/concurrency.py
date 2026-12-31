"""Run after social.sql in a disposable, isolated PostgreSQL CI database."""
import json
import subprocess
import time

A = "00000000-0000-4000-8000-000000000001"
B = "00000000-0000-4000-8000-000000000002"
SA = "10000000-0000-4000-8000-000000000001"
SB = "10000000-0000-4000-8000-000000000002"
PSQL = ["psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1"]


def run(sql):
    result = subprocess.run([*PSQL, "-c", sql], text=True, capture_output=True, timeout=25)
    if result.returncode != 0:
        raise AssertionError(result.stderr.strip())
    return result.stdout.strip().splitlines()


def set_user(user=A, session=SA):
    return f"set role authenticated; select veloq_test.as_user('{user}','{session}');"


def assert_rpc(expr, role=A, session=SA, expected=200):
    output = run(set_user(role, session) + f"select {expr}; select current_setting('response.status',true);")
    assert int(output[-1]) == expected, output
    return json.loads(output[-2])


def race(first, second, second_status):
    # First RPC holds the exact production serialization lock until COMMIT.
    # Observe lock contention instead of trusting a fixed scheduling delay.
    sql = f"begin; {set_user()} select {first}; select pg_sleep(3); commit;"
    process = subprocess.Popen([*PSQL, "-c", sql], text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise AssertionError("First transaction exited before race.")
            if run("select pg_try_advisory_lock(784203613)")[-1] == "f":
                break
            time.sleep(.03)
        else:
            raise AssertionError("First transaction never acquired serialization lock.")
        assert_rpc(second, expected=second_status)
        _, error = process.communicate(timeout=10)
        assert process.returncode == 0, error
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=5)


def main():
    name = run("select current_database()")[-1]
    if name != "veloq_test":
        raise SystemExit("Only run in the disposable veloq_test database.")
    pid = run(f"select party from veloq_private.members where user_id='{A}'")[-1]
    path = f"parties/{pid}"
    enable = f"""veloq_test.rpc('PUT','{path}/sharing','{{"enabled":true}}')"""
    revoke = f"""veloq_test.rpc('PUT','{path}/sharing','{{"enabled":false}}')"""
    # Explicitly authenticate each transaction. Fix clock is computed in SQL,
    # and the code must not allow a late publisher to recreate a stopped lease.
    publish = (f"veloq_test.rpc('PUT','{path}/location',jsonb_build_object('lat',12.3,'lon',-76.5,"
               " 'at',extract(epoch from clock_timestamp())))")
    late_publish = publish[:-1] + ",403)"
    assert_rpc(enable)
    race(revoke, late_publish, 403)
    assert run("select count(*) from veloq_private.live")[-1] == "0"
    assert_rpc(enable)
    race(publish, revoke, 200)
    assert run("select count(*) from veloq_private.live")[-1] == "0"
    # Host deletion must remove the member and every pin, also gallery/tombstone.
    assert_rpc(enable, B, SB)
    assert_rpc(publish, B, SB)
    assert run("select count(*) from veloq_private.live")[-1] == "1"
    run(set_user() + """select veloq_test.rpc('DELETE','me','{"confirm":true}');""")
    assert run("select count(*) from veloq_private.live")[-1] == "0"
    assert run(f"select count(*) from veloq_private.garage where owner='{A}'")[-1] == "0"
    assert run(f"select count(*) from veloq_private.summaries where owner='{A}'")[-1] == "0"
    assert run(f"select count(*) from auth.users where id='{A}'")[-1] == "0"
    assert assert_rpc("veloq_test.rpc('GET','parties/current')", B, SB) == {"party": None}
    assert_rpc("veloq_test.rpc('GET','me','{}',401)", expected=401)
    # Failed invite guesses are counted as well as successes.
    run(f"delete from veloq_private.rates where owner='{B}' and bucket='codes'")
    for _ in range(31):
        body = run(set_user(B, SB) + "select public.veloq_social('GET','parties/preview/00000000','{}','{}'); select current_setting('response.status',true);")
    assert int(body[-1]) == 429
    print("Concurrent stop/publish, host deletion and failed-attempt rate limits passed.")


if __name__ == "__main__":
    main()
