-- Execute as disposable CI database owner, after fixture + schema migration.
-- Each assertion calls the exact production RPC using impersonated API roles.
create function veloq_test.rpc(method text,path text,body jsonb default '{}'::jsonb,expected integer default 200,query jsonb default '{}'::jsonb)
returns jsonb language plpgsql as $$
declare result jsonb; got integer;
begin
  result:=public.veloq_social(method,path,query,body);
  got:=current_setting('response.status',true)::integer;
  perform veloq_test.check(got=expected,format('%s %s status %s != %s; %s',method,path,got,expected,result));
  if got<>200 then perform veloq_test.check(result?'error','missing error'); end if;
  return result;
end;
$$;
select veloq_test.check(not has_function_privilege('anon','public.veloq_social(text,text,jsonb,jsonb)','EXECUTE'),'anon must not execute');
select veloq_test.check(has_function_privilege('authenticated','public.veloq_social(text,text,jsonb,jsonb)','EXECUTE'),'authenticated RPC grant');
select veloq_test.check(not has_schema_privilege('authenticated','veloq_private','USAGE'),'no private schema visibility');
select veloq_test.check(not exists(select 1 from pg_class c join pg_namespace n on c.relnamespace=n.oid
 where n.nspname='veloq_private' and c.relkind='r' and (
   not c.relrowsecurity or has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE') or
   has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE'))),'all app tables RLS enabled with no client grants');
select veloq_test.check((select relpersistence='u' from pg_class where oid='veloq_private.live'::regclass),'latest pins unlogged');
set role anon;
do $$ begin
  perform public.veloq_social('GET','me','{}','{}');
  raise exception 'anonymous execution succeeded';
exception when insufficient_privilege then null; end $$;
reset role;
set role authenticated;
do $$ begin
  perform count(*) from veloq_private.profiles;
  raise exception 'raw table read succeeded';
exception when insufficient_privilege then null; end $$;
select set_config('request.jwt.claims','{}',false);
select veloq_test.rpc('GET','me','{}',401);
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002');
select veloq_test.rpc('GET','me','{}',401); -- signed uid/session mismatch
select veloq_test.as_user('00000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000004');
select veloq_test.rpc('POST','profile','{"handle":"bad","displayName":"Unconfirmed"}',401);
select veloq_test.as_user('00000000-0000-4000-8000-000000000005','10000000-0000-4000-8000-000000000005');
select veloq_test.rpc('POST','profile','{"handle":"anon","displayName":"Anonymous"}',401);
select veloq_test.as_user('00000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000006');
select veloq_test.rpc('DELETE','me','{"confirm":true}'); -- even before setup
select veloq_test.rpc('GET','me','{}',401);
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
select veloq_test.rpc('GET','me','{}',404);
select veloq_test.rpc('POST','profile','{"handle":"ALPHA","displayName":"Alpha"}');
select veloq_test.check(veloq_test.rpc('GET','me/garage')->'vehicles'='[]'::jsonb,'private by default');
select veloq_test.as_user('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
select veloq_test.rpc('POST','profile','{"handle":"alpha","displayName":"Duplicate"}',409);
select veloq_test.rpc('POST','profile','{"handle":"beta","displayName":"Beta"}');
select veloq_test.as_user('00000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003');
select veloq_test.rpc('POST','profile','{"handle":"charlie","displayName":"Charlie"}');
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
select veloq_test.rpc('POST','friends/request','{"handle":"beta"}');
select veloq_test.rpc('PUT','me/garage/20000000-0000-4000-8000-000000000001','{"label":"Car","make":"Example","model":"Touring","vin":"PRIVATE"}',400);
select veloq_test.rpc('PUT','me/garage/20000000-0000-4000-8000-000000000001','{"label":"Car","make":"Example","model":"Touring"}');
select veloq_test.as_user('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
select veloq_test.rpc('GET','friends/00000000-0000-4000-8000-000000000001/profile','{}',404);
select veloq_test.rpc('POST','friends/accept','{"id":"00000000-0000-4000-8000-000000000001"}');
select veloq_test.check(veloq_test.rpc('GET','friends/00000000-0000-4000-8000-000000000001/profile')->'garage'=
 '[{"id":"20000000-0000-4000-8000-000000000001","label":"Car","make":"Example","model":"Touring"}]'::jsonb,'friend gets only chosen garage fields');
select veloq_test.rpc('DELETE','me/garage/20000000-0000-4000-8000-000000000001');
select veloq_test.check(jsonb_array_length(veloq_test.rpc('GET','friends/00000000-0000-4000-8000-000000000001/profile')->'garage')=1,'other cannot unpublish owner car');
select veloq_test.as_user('00000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003');
select veloq_test.rpc('GET','friends/00000000-0000-4000-8000-000000000001/profile','{}',404);
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
select veloq_test.rpc('DELETE','me/garage/20000000-0000-4000-8000-000000000001');
select veloq_test.as_user('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
select veloq_test.check(veloq_test.rpc('GET','friends/00000000-0000-4000-8000-000000000001/profile')->'garage'='[]'::jsonb,'unpublish immediately');
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
select veloq_test.rpc('PUT','me/garage/20000000-0000-4000-8000-000000000001','{"label":"Car","make":"","model":""}');
select veloq_test.rpc('DELETE','friends/00000000-0000-4000-8000-000000000002');
select veloq_test.as_user('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
select veloq_test.rpc('GET','friends/00000000-0000-4000-8000-000000000001/profile','{}',404);
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
select veloq_test.rpc('PUT','summaries/30000000-0000-4000-8000-000000000001','{"baseRevision":0,"startedAt":1800000000,"durationS":60,"distanceM":100}');
select veloq_test.rpc('PUT','summaries/30000000-0000-4000-8000-000000000001','{"baseRevision":0,"startedAt":1800000000,"durationS":60,"distanceM":100}',409);
select veloq_test.check(jsonb_array_length(veloq_test.rpc('GET','me/export')->'garage')=1,'own export garage');
select veloq_test.check(jsonb_array_length(veloq_test.rpc('GET','summaries','{}',200,'{"after":0}')->'items')=1,'summary paging');
select veloq_test.rpc('DELETE','summaries/30000000-0000-4000-8000-000000000001','{"baseRevision":1}');
select veloq_test.check(veloq_test.rpc('GET','summaries','{}',200,'{"after":1}')->'items'->0->'deleted'='true'::jsonb,'summary tombstone');
select veloq_test.as_user('00000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003');
select veloq_test.check(veloq_test.rpc('GET','summaries')->'items'='[]'::jsonb,'cross-account summary isolation');
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
select created->>'id' as pid,created->>'code' as code from (select veloq_test.rpc('POST','parties','{"name":"Private test"}') created) x \gset
select veloq_test.rpc('PUT','parties/'||:'pid'||'/location',jsonb_build_object('lat',12.3,'lon',-76.5,'at',extract(epoch from clock_timestamp())),403);
select veloq_test.as_user('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
select veloq_test.check(not (veloq_test.rpc('GET','parties/preview/'||:'code')?'members'),'preview never returns member pins');
select veloq_test.check(veloq_test.rpc('POST','parties/join',jsonb_build_object('code',:'code'))->'members'->0->'sharing'='false','join is private');
select veloq_test.as_user('00000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003');
select veloq_test.rpc('GET','parties/'||:'pid','{}',404);
select veloq_test.rpc('PUT','parties/'||:'pid'||'/sharing','{"enabled":true}',404);
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
select veloq_test.rpc('PUT','parties/'||:'pid'||'/sharing','{"enabled":true}');
select veloq_test.rpc('PUT','parties/'||:'pid'||'/location',jsonb_build_object('lat',12.3,'lon',-76.5,'at',extract(epoch from clock_timestamp())));
select veloq_test.as_user('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
select veloq_test.check(veloq_test.rpc('GET','parties/'||:'pid')->'members'->0->'location'->'lat'='12.3'::jsonb,'member sees opted-in latest fix');
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000011');
select veloq_test.rpc('PUT','parties/'||:'pid'||'/location',jsonb_build_object('lat',12.3,'lon',-76.5,'at',extract(epoch from clock_timestamp())),403);
reset role;
-- Simulate elapsed time without sleeping; exact purge routine used by pg_cron.
update veloq_private.live set fix_at=extract(epoch from clock_timestamp())-31;
select veloq_private.purge();
select veloq_test.check((select fix_at is null and lat is null and lon is null from veloq_private.live limit 1),'purge removes stale coordinates');
set role authenticated;
select veloq_test.as_user('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
select veloq_test.check(veloq_test.rpc('GET','parties/'||:'pid')->'members'->0->'location'='null'::jsonb,'expired fix invisible to party');
reset role;
update veloq_private.live set expires_at=extract(epoch from clock_timestamp())-1;
select veloq_private.purge();
select veloq_test.check(not exists(select 1 from veloq_private.live),'expired lease removed');
set role authenticated;
select veloq_test.as_user('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000011');
select veloq_test.rpc('PUT','parties/'||:'pid'||'/sharing','{"enabled":true}');
select veloq_test.rpc('PUT','parties/'||:'pid'||'/location',jsonb_build_object('lat',12.3,'lon',-76.5,'at',extract(epoch from clock_timestamp())));
select veloq_test.rpc('DELETE','session');
select veloq_test.rpc('GET','me','{}',401);
reset role;
select veloq_test.check(not exists(select 1 from veloq_private.live),'local signout revokes pin');
set role authenticated;
select veloq_test.as_user('00000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003',500);
select veloq_test.rpc('DELETE','me','{"confirm":true}',403);
select veloq_test.as_user('00000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003');
select veloq_test.rpc('DELETE','me','{"confirm":true}');
select veloq_test.rpc('GET','me','{}',401);
reset role;
select veloq_test.check(not exists(select 1 from auth.users where id='00000000-0000-4000-8000-000000000003'),'deleted managed identity');
-- Verify a revoked Auth session is no longer accepted even with old valid JWT.
delete from auth.sessions where id='10000000-0000-4000-8000-000000000007';
set role authenticated;
select veloq_test.as_user('00000000-0000-4000-8000-000000000007','10000000-0000-4000-8000-000000000007');
select veloq_test.rpc('GET','me','{}',401);
reset role;
-- A and B stay in this synthetic room for the separate concurrency test.
select 'SQL integration assertions passed' as result;
