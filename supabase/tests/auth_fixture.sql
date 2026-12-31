-- DANGER: disposable PostgreSQL CI database only, never a hosted Supabase DB.
-- Minimal Auth schema mirrors the documented auth.users, auth.sessions IDs,
-- email_confirmed_at, is_anonymous and signed JWT claim helpers.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create table auth.users (
  id uuid primary key, email_confirmed_at timestamptz, is_anonymous boolean not null default false
);
create table auth.sessions (
  id uuid primary key, user_id uuid not null references auth.users(id) on delete cascade
);
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb;
$$;
create function auth.uid() returns uuid language sql stable as $$
  select (auth.jwt()->>'sub')::uuid;
$$;
grant usage on schema auth to authenticated,anon;
grant execute on function auth.uid(),auth.jwt() to authenticated,anon;
create schema veloq_test;
grant usage on schema veloq_test to authenticated,anon;
create function veloq_test.check(ok boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(ok,false) then raise exception 'FAIL: %',msg; end if; end;
$$;
create function veloq_test.as_user(uid uuid, sid uuid, password_age integer default 0) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub',uid,'session_id',sid,'role','authenticated','amr',
    jsonb_build_array(jsonb_build_object('method','password','timestamp',floor(extract(epoch from clock_timestamp()))-password_age)))::text,false);
end;
$$;
insert into auth.users values
  ('00000000-0000-4000-8000-000000000001',now(),false),
  ('00000000-0000-4000-8000-000000000002',now(),false),
  ('00000000-0000-4000-8000-000000000003',now(),false),
  ('00000000-0000-4000-8000-000000000004',null,false),
  ('00000000-0000-4000-8000-000000000005',now(),true),
  ('00000000-0000-4000-8000-000000000006',now(),false),
  ('00000000-0000-4000-8000-000000000007',now(),false);
insert into auth.sessions values
  ('10000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000002'),
  ('10000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000003'),
  ('10000000-0000-4000-8000-000000000004','00000000-0000-4000-8000-000000000004'),
  ('10000000-0000-4000-8000-000000000005','00000000-0000-4000-8000-000000000005'),
  ('10000000-0000-4000-8000-000000000006','00000000-0000-4000-8000-000000000006'),
  ('10000000-0000-4000-8000-000000000007','00000000-0000-4000-8000-000000000007');
