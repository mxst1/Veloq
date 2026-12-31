# Managed Supabase social beta (free project)

The native app can keep its existing privately hosted Python service separately.
This is a new hosted database, not a migration of local SQLite passwords or local
drives. Never copy SQLite test accounts into Auth or commit credentials.

## Operator setup and gates

1. Create an owner-approved free Supabase project. Record its **project URL and
   public publishable key only** for the app. Never ship the secret/service_role
   key, database password or admin credentials. Use the project's HTTPS URL.
2. For this **invite-only beta**, keep email/password authentication on and
   public self-registration and anonymous login off. Provision separate
   authorized tester accounts through the operator's managed Auth flow. The
   client does not fake authentication or bypass the server's confirmed-user
   check. A future self-registration release requires enabled email confirmation,
   working delivery and an explicitly approved change to both the service and
   the app's `VELOQ_HOSTED_SIGNUP_ENABLED=YES` build flag. Built-in email delivery
   has limits; do not turn on paid services without owner approval.
3. Run the `Veloq Supabase schema checks` GitHub workflow on the scoped test
   branch before deployment. It applies the exact schema to a disposable
   PostgreSQL 16 database with synthetic Auth claims/session fixtures. This
   validates SQL compilation, API behavior and concurrent revocation, not
   actual hosted Supabase Auth/HTTP gateway or real-device operation.
4. In the correct fresh project's SQL Editor or migration runner, apply both
   migrations in timestamp order. The first creates private data and RPC; the
   second installs/uses pg_cron and schedules expiry. Do not allow real
   location sharing if the cleanup migration fails. Check:
   ```sql
   select jobname, schedule, active from cron.job
   where jobname in ('veloq-expire-private-data','veloq-cleanup-job-metadata');
   select j.jobname,d.status,d.start_time,d.end_time
   from cron.job j join cron.job_run_details d on j.jobid=d.jobid
   where j.jobname='veloq-expire-private-data'
   order by d.start_time desc limit 3;
   ```
   Confirm the 30-second job is active and has succeeded. The SQL CI test invokes
   the same purge routine; the hosted job itself requires this additional check.
5. Verify on the actual project: confirmed disposable accounts (with owner
   approval), a valid access token, a friend request/accept, explicitly
   published/unpublished garage metadata, a private party with opt-in sharing,
   auth signout/revocation, account deletion and unauthorized reads. Use only
   synthetic coordinates and disposable credentials. Exercise normal app
   requests through the actual HTTPS Data API, not merely the SQL owner role.

Official references: [Functions and permissions](https://supabase.com/docs/guides/database/functions),
[RLS](https://supabase.com/docs/guides/database/postgres/row-level-security),
[Auth and user deletion](https://supabase.com/docs/guides/auth/managing-user-data),
[JWT claims](https://supabase.com/docs/guides/auth/jwt-fields),
[Cron](https://supabase.com/docs/guides/cron/quickstart),
[PostgREST status/headers](https://docs.postgrest.org/en/stable/references/transactions.html).

## Client contract

Use Supabase Auth's password login, refresh tokens, and logout for provisioned
accounts. The client supports a separate future email-confirmed signup mode;
it remains disabled for the invite-only beta. The native app stores its session securely and does
not submit passwords to the social RPC. JWTs are verified by Supabase's Data
API. Each call additionally checks the authenticated identity and session row.

For every social call send:

```http
POST /rest/v1/rpc/veloq_social HTTP/1.1
apikey: <public publishable key>
Authorization: Bearer <user access JWT>
Content-Type: application/json
```

```json
{"p_method":"GET","p_path":"me","p_query":{},"p_body":{}}
```

All four keys are required. Logical methods and response objects match the
[Python private-development contract](../server/README.md), not HTTP methods
at the RPC itself. Paths omit any leading slash or `/v1`; summaries cursor
goes in `p_query:{"after":0}`. The endpoint is authenticated-only. For a
logical error, the response is `{"error":"message"}` with a matching HTTP
status. Platform/Auth errors can use different envelope formats.

Differences from the Python API:

- There is no `register` or `login` RPC. GoTrue manages email and passwords.
- `POST profile` with `{"handle":"example","displayName":"Example"}` returns
  `User`; calls before profile setup return 404. The user must have a confirmed
  Auth account and a valid auth session. User IDs are managed Auth UUIDs.
- `DELETE session` with an empty body revokes this App RPC session and clears
  its live lease immediately, even if subsequent GoTrue logout fails. Follow
  with normal local GoTrue logout, and erase the local stored session.
- `DELETE me` with `{"confirm":true}` requires a fresh managed password login
  for the same email and a signed password AMR timestamp within 120 seconds.
  It deletes the managed Auth user and cascades app-owned records. This also
  works before profile setup. A stale token or unrelated session cannot call
  the API again. There is no password in the RPC body.
- User data exports include only the requesting user's profile, relationships,
  explicitly published garage fields, and manually synced summary totals.
  Account email stays managed by Auth; peer profiles never include it.

The client must never automatically publish any local garage, summary or
location data. Party membership/invites and friendship are independent;
every member who holds a valid private code can join and see currently
opted-in live members, so disclose this before explicit permission.

## Location retention & security boundary

All app tables live in a non-exposed schema, have RLS enabled, and no policies
or table privileges for API roles. The single authenticated security-definer
function pins its search path and authorizes every route against verified
session identity, with strict input bounds and serialized changes. No client
is granted elevated credentials. Pin storage is UNLOGGED and contains at most
one latest fix and one short publisher lease per member, never route history.
An inactive lease expires after 60 seconds; a fix is no longer readable at age
30 seconds. Stop/leave/end/account delete and explicit session revocation
remove the live row as part of the transaction. A fresh late publish cannot
recreate a revoked lease. Auth session deletion also cascades the live row.

The cron routine clears stale lat/lon/fix timestamp values and removes expired
leases, parties and old rate windows on a 30-second schedule, independent of
client polling. Successful/failed expected request attempts both count toward
rate limits. Requests also run cleanup eagerly. This is bounded application
retention, **not a promise of instantaneous disk-sector erasure or deletion
from provider backups, snapshots, operator access logs, or screenshots**.
If cron runs late, stale fixes remain unreadable by application clients but
physical table cleanup may be delayed. The operator must monitor job success,
never log request bodies/JWTs/invite codes/coordinates, and take location
sharing out of service if the cleanup fails repeatedly. Do not add raw tables
or realtime publications to exposed schemas. No navigation, speed competition,
route sharing or traffic-gap features are included.

Free hosting quotas/rate limits and email limits may change; no guaranteed
uptime or production-grade abuse prevention is claimed by this private beta.
Review privacy/security before public release.
