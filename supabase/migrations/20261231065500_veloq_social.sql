-- Private Veloq hosted beta. No account/password rows in the app schema.
-- Only one authenticated RPC is exposed. Private schema has no client grants.
begin;
create schema veloq_private;
revoke all on schema veloq_private from public, anon, authenticated, service_role;

create table veloq_private.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  handle text unique not null check (handle ~ '^[a-z0-9_]{3,24}$'),
  name text not null check (length(name) between 1 and 40)
);
create table veloq_private.friends (
  a uuid not null references veloq_private.profiles(id) on delete cascade,
  b uuid not null references veloq_private.profiles(id) on delete cascade,
  sender uuid not null,
  accepted boolean not null default false,
  primary key(a,b), check(a<b), check(sender in (a,b))
);
create index friends_b_idx on veloq_private.friends(b);
create table veloq_private.garage (
  owner uuid not null references veloq_private.profiles(id) on delete cascade,
  id uuid not null,
  label text not null check(length(label) between 1 and 60),
  make text not null check(length(make)<=60),
  model text not null check(length(model)<=60),
  primary key(owner,id)
);
create table veloq_private.parties (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text unique not null check(code ~ '^[A-Z2-9]{8}$'),
  host uuid not null references veloq_private.profiles(id) on delete cascade,
  expires_at double precision not null
);
create index parties_expiry_idx on veloq_private.parties(expires_at);
create table veloq_private.members (
  user_id uuid primary key references veloq_private.profiles(id) on delete cascade,
  party uuid not null references veloq_private.parties(id) on delete cascade,
  unique(user_id,party)
);
create index members_party_idx on veloq_private.members(party);
-- Intentional UNLOGGED latest state: no history, no replication/WAL of pins.
-- Loss on DB restart is safe: everyone must opt in again.
create unlogged table veloq_private.live (
  user_id uuid primary key,
  party uuid not null,
  publisher uuid not null references auth.sessions(id) on delete cascade,
  expires_at double precision not null,
  lat double precision,
  lon double precision,
  fix_at double precision,
  foreign key(user_id,party) references veloq_private.members(user_id,party) on delete cascade,
  check ((lat is null and lon is null and fix_at is null) or
         (lat is not null and lon is not null and fix_at is not null))
);
create index live_expiry_idx on veloq_private.live(expires_at);
create index live_session_idx on veloq_private.live(publisher);
create table veloq_private.revoked_sessions (
  id uuid primary key references auth.sessions(id) on delete cascade
);
create table veloq_private.summaries (
  owner uuid not null references veloq_private.profiles(id) on delete cascade,
  id uuid not null,
  rev bigint not null,
  deleted boolean not null,
  start_at double precision,
  duration_s double precision,
  distance_m double precision,
  primary key(owner,id), unique(owner,rev)
);
create table veloq_private.rates (
  owner uuid not null references auth.users(id) on delete cascade,
  bucket text not null,
  window_start bigint not null,
  n integer not null,
  primary key(owner,bucket)
);
alter table veloq_private.profiles enable row level security;
alter table veloq_private.friends enable row level security;
alter table veloq_private.garage enable row level security;
alter table veloq_private.parties enable row level security;
alter table veloq_private.members enable row level security;
alter table veloq_private.live enable row level security;
alter table veloq_private.revoked_sessions enable row level security;
alter table veloq_private.summaries enable row level security;
alter table veloq_private.rates enable row level security;
revoke all on all tables in schema veloq_private from public, anon, authenticated, service_role;

create function veloq_private.require(ok boolean, code text, msg text) returns void
language plpgsql set search_path = '' as $$
begin
  if not coalesce(ok,false) then raise exception using errcode='PT'||code,message=msg; end if;
end;
$$;
create function veloq_private.fields(b jsonb, req text[], opt text[] default array[]::text[]) returns void
language plpgsql set search_path = '' as $$
begin
  perform veloq_private.require(jsonb_typeof(b)='object','400','Expected an object.');
  perform veloq_private.require(b ?& req and not exists (
    select 1 from jsonb_object_keys(b) as k(key) where not (k.key=any(req||opt))
  ),'400','Unexpected or missing fields.');
end;
$$;
create function veloq_private.text_value(b jsonb, k text, lo integer, hi integer) returns text
language plpgsql set search_path = '' as $$
declare v text;
begin
  perform veloq_private.require(jsonb_typeof(b->k)='string','400','Invalid '||k||'.');
  v := btrim(b->>k);
  perform veloq_private.require(length(v) between lo and hi and v !~ '[[:cntrl:]]','400','Invalid '||k||'.');
  return v;
end;
$$;
create function veloq_private.uuid_value(v text, code text default '400') returns uuid
language plpgsql set search_path = '' as $$
begin
  perform veloq_private.require(v ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',code,'Invalid identifier.');
  return v::uuid;
end;
$$;
create function veloq_private.numeric_value(b jsonb, k text, lo numeric, hi numeric) returns numeric
language plpgsql set search_path = '' as $$
declare v numeric;
begin
  perform veloq_private.require(jsonb_typeof(b->k)='number','400','Invalid '||k||'.');
  v := (b->>k)::numeric;
  perform veloq_private.require(v between lo and hi,'400','Invalid '||k||'.');
  return v;
end;
$$;
create function veloq_private.user_json(uid uuid) returns jsonb
language sql set search_path = '' as $$
  select jsonb_build_object('id',p.id,'handle',p.handle,'displayName',p.name)
    from veloq_private.profiles p where p.id=uid;
$$;
create function veloq_private.garage_json(uid uuid) returns jsonb
language sql set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',g.id,'label',g.label,'make',g.make,'model',g.model)
       order by lower(g.label),g.id),'[]'::jsonb) from veloq_private.garage g where g.owner=uid;
$$;
create function veloq_private.friends_json(uid uuid) returns jsonb
language sql set search_path = '' as $$
  select jsonb_build_object(
    'friends',coalesce(jsonb_agg(veloq_private.user_json(p.id) order by p.handle) filter(where f.accepted),'[]'::jsonb),
    'incoming',coalesce(jsonb_agg(veloq_private.user_json(p.id) order by p.handle) filter(where not f.accepted and f.sender<>uid),'[]'::jsonb),
    'outgoing',coalesce(jsonb_agg(veloq_private.user_json(p.id) order by p.handle) filter(where not f.accepted and f.sender=uid),'[]'::jsonb))
  from veloq_private.friends f join veloq_private.profiles p on p.id=case when f.a=uid then f.b else f.a end
  where f.a=uid or f.b=uid;
$$;
create function veloq_private.party_json(pid uuid, uid uuid, now_s double precision) returns jsonb
language plpgsql set search_path = '' as $$
declare p veloq_private.parties%rowtype;
begin
  select * into p from veloq_private.parties where id=pid and expires_at>now_s
    and exists(select 1 from veloq_private.members m where m.party=pid and m.user_id=uid);
  perform veloq_private.require(found,'404','Party not found or expired.');
  return jsonb_build_object('id',p.id,'name',p.name,'hostID',p.host,'code',p.code,'expiresAt',p.expires_at,
    'members',(select coalesce(jsonb_agg(jsonb_build_object(
      'user',veloq_private.user_json(m.user_id),'sharing',l.publisher is not null,
      'location',case when l.fix_at>now_s-30 then jsonb_build_object('lat',l.lat,'lon',l.lon,'at',l.fix_at) else null end
    ) order by u.handle),'[]'::jsonb)
    from veloq_private.members m join veloq_private.profiles u on u.id=m.user_id
    left join veloq_private.live l on l.party=m.party and l.user_id=m.user_id and l.expires_at>now_s
       and not exists(select 1 from veloq_private.revoked_sessions r where r.id=l.publisher)
    where m.party=pid));
end;
$$;
create function veloq_private.summary_json(s veloq_private.summaries) returns jsonb
language sql set search_path = '' as $$
  select jsonb_build_object('id',s.id,'revision',s.rev,'deleted',s.deleted) ||
    case when s.deleted then '{}'::jsonb else jsonb_build_object('startedAt',s.start_at,'durationS',s.duration_s,'distanceM',s.distance_m) end;
$$;
create function veloq_private.new_code() returns text
language plpgsql set search_path = '' as $$
declare b bytea; c text; i integer; alphabet constant text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  loop
    b:=uuid_send(gen_random_uuid()); c:='';
    for i in 8..15 loop c:=c||substr(alphabet,(get_byte(b,i)%32)+1,1); end loop;
    if not exists(select 1 from veloq_private.parties p where p.code=c) then return c; end if;
  end loop;
end;
$$;
-- Cleanup scheduled independently of requests; readers also enforce wall-clock TTL.
create function veloq_private.purge() returns void
language plpgsql set search_path = '' as $$
declare now_s double precision:=extract(epoch from clock_timestamp());
begin
  perform pg_advisory_xact_lock(784203613);
  delete from veloq_private.parties where expires_at<=now_s;
  delete from veloq_private.live l where expires_at<=now_s
    or exists(select 1 from veloq_private.revoked_sessions r where r.id=l.publisher);
  update veloq_private.live set lat=null,lon=null,fix_at=null where fix_at<=now_s-30;
  delete from veloq_private.rates where window_start < now_s-3600;
end;
$$;
-- Bounds failed and successful attempts alike; expected errors are caught by
-- the dispatcher outside the inner subtransaction so counters are retained.
create function veloq_private.take_rate(uid uuid, key text, max_n integer, seconds integer, now_s double precision) returns boolean
language plpgsql set search_path = '' as $$
declare used integer; win bigint:=floor(now_s/seconds)::bigint*seconds;
begin
  insert into veloq_private.rates as r(owner,bucket,window_start,n) values(uid,key,win,1)
  on conflict(owner,bucket) do update set n=case when r.window_start=excluded.window_start then least(r.n+1,max_n+1) else 1 end,
    window_start=excluded.window_start returning n into used;
  return used<=max_n;
end;
$$;

create function public.veloq_social(p_method text,p_path text,p_query jsonb,p_body jsonb) returns jsonb
language plpgsql security definer volatile set search_path = '' as $$
declare
  uid uuid; sess uuid; jwt jsonb; now_s double precision; route text[];
  method text:=p_method; b jsonb:=p_body; q jsonb:=p_query;
  handled text; nm text; mk text; md text; invite text; pid uuid; cur uuid; target uuid; lo uuid; hi uuid;
  p veloq_private.parties%rowtype; live_row veloq_private.live%rowtype;
  sharing boolean; lat_v double precision; lon_v double precision; fix_v double precision;
  old veloq_private.summaries%rowtype; saved veloq_private.summaries%rowtype;
  vid uuid; base numeric; new_rev bigint; cursor_v bigint; items jsonb; next_cursor bigint; more boolean;
  status_code text; msg text; bucket text; limit_n integer; interval_n integer;
begin
  perform set_config('response.status','200',true);
  perform set_config('response.headers','[{"Cache-Control":"no-store"},{"Referrer-Policy":"no-referrer"}]',true);
  -- Supabase/PostgREST verifies the JWT. Recheck a real live auth session and
  -- confirmed non-anonymous identity for every call to reject stale JWTs.
  jwt:=auth.jwt(); uid:=auth.uid();
  if uid is null or coalesce(jwt->>'role','')<>'authenticated' or
     coalesce(jwt->>'session_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    perform set_config('response.status','401',true); return '{"error":"Sign in again."}'::jsonb;
  end if;
  sess:=(jwt->>'session_id')::uuid;
  perform pg_advisory_xact_lock(784203613);
  now_s:=extract(epoch from clock_timestamp());
  if not exists(select 1 from auth.users u join auth.sessions s on s.user_id=u.id
    where u.id=uid and s.id=sess and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false))
     or exists(select 1 from veloq_private.revoked_sessions r where r.id=sess) then
    perform set_config('response.status','401',true); return '{"error":"Sign in again."}'::jsonb;
  end if;
  if not veloq_private.take_rate(uid,'all',240,60,now_s) then
    perform set_config('response.status','429',true); return '{"error":"Too many requests. Try again later."}'::jsonb;
  end if;
  -- Additional per-route abuse limits. No input values (codes, passwords,
  -- coordinates) are persisted in throttling records.
  if p_path like 'parties/preview/%' or p_path='parties/join' then bucket:='codes';limit_n:=30;interval_n:=300;
  elsif p_path='parties' and method='POST' then bucket:='create';limit_n:=12;interval_n:=300;
  elsif p_path like 'friends/%' and method<>'GET' then bucket:='friends';limit_n:=60;interval_n:=300;
  elsif p_path like 'me/garage/%' and method<>'GET' then bucket:='garage';limit_n:=60;interval_n:=300;
  elsif p_path='profile' then bucket:='profile';limit_n:=12;interval_n:=300;
  elsif p_path='me' and method='DELETE' then bucket:='delete';limit_n:=10;interval_n:=300;
  end if;
  if bucket is not null and not veloq_private.take_rate(uid,bucket,limit_n,interval_n,now_s) then
    perform set_config('response.status','429',true); return '{"error":"Too many requests. Try again later."}'::jsonb;
  end if;
  perform veloq_private.purge();
  begin
    perform veloq_private.require(method in ('GET','POST','PATCH','PUT','DELETE') and length(p_path) between 1 and 256
      and p_path ~ '^[A-Za-z0-9_/-]+$' and p_path not like '%//%' and p_path not like '/%' and p_path not like '%/',
      '400','Invalid operation.');
    perform veloq_private.require(jsonb_typeof(q)='object' and jsonb_typeof(b)='object' and octet_length(b::text)<=16384,'400','Invalid payload.');
    if not (method='GET' and p_path='summaries') then perform veloq_private.fields(q,array[]::text[]); end if;
    if method='GET' then perform veloq_private.fields(b,array[]::text[]); end if;
    route:=string_to_array(p_path,'/');
    if method='DELETE' and p_path='session' then
      perform veloq_private.fields(b,array[]::text[]);
      insert into veloq_private.revoked_sessions(id) values(sess) on conflict do nothing;
      delete from veloq_private.live where publisher=sess; return '{}'::jsonb;
    end if;
    if method='DELETE' and p_path='me' then
      perform veloq_private.fields(b,array['confirm']);
      perform veloq_private.require(b->'confirm'='true'::jsonb,'400','Confirm deletion first.');
      -- Signed AMR password timestamp, not a client timestamp or metadata.
      perform veloq_private.require(exists(select 1 from jsonb_array_elements(
        case when jsonb_typeof(jwt->'amr')='array' then jwt->'amr' else '[]'::jsonb end
      ) as entry(v) where v->>'method'='password' and
       case when jsonb_typeof(v->'timestamp')='number' then (v->>'timestamp')::numeric between now_s-120 and now_s+5 else false end),
       '403','Sign in with your password again before deleting.');
      delete from auth.users where id=uid;
      return '{}'::jsonb;
    end if;
    if method='POST' and p_path='profile' then
      perform veloq_private.fields(b,array['handle','displayName']);
      handled:=lower(veloq_private.text_value(b,'handle',3,24)); nm:=veloq_private.text_value(b,'displayName',1,40);
      perform veloq_private.require(handled ~ '^[a-z0-9_]{3,24}$','400','Handle must be 3-24 ASCII letters, numbers or underscores.');
      if exists(select 1 from veloq_private.profiles where id=uid) then
        perform veloq_private.require(exists(select 1 from veloq_private.profiles where id=uid and handle=handled),'409','Profile already exists.');
        return veloq_private.user_json(uid);
      end if;
      perform veloq_private.require(not exists(select 1 from veloq_private.profiles where handle=handled),'409','Handle unavailable.');
      insert into veloq_private.profiles values(uid,handled,nm); return veloq_private.user_json(uid);
    end if;
    perform veloq_private.require(exists(select 1 from veloq_private.profiles where id=uid),'404','Create your profile first.');
    if method='GET' and p_path='me' then return veloq_private.user_json(uid); end if;
    if method='PATCH' and p_path='me' then
      perform veloq_private.fields(b,array['displayName']); nm:=veloq_private.text_value(b,'displayName',1,40);
      update veloq_private.profiles set name=nm where id=uid; return veloq_private.user_json(uid);
    end if;
    if method='GET' and p_path='me/export' then
      return jsonb_build_object('user',veloq_private.user_json(uid),'friends',veloq_private.friends_json(uid),'garage',veloq_private.garage_json(uid),
       'summaries',(select coalesce(jsonb_agg(veloq_private.summary_json(s) order by s.rev),'[]'::jsonb) from veloq_private.summaries s where s.owner=uid and not s.deleted));
    end if;
    if method='GET' and p_path='me/garage' then return jsonb_build_object('vehicles',veloq_private.garage_json(uid)); end if;
    if route[1:2]=array['me','garage'] and cardinality(route)=3 and method in ('PUT','DELETE') then
      vid:=veloq_private.uuid_value(route[3]);
      if method='DELETE' then
        perform veloq_private.fields(b,array[]::text[]); delete from veloq_private.garage where owner=uid and id=vid; return '{}'::jsonb;
      end if;
      perform veloq_private.fields(b,array['label','make','model']);
      nm:=veloq_private.text_value(b,'label',1,60); mk:=veloq_private.text_value(b,'make',0,60); md:=veloq_private.text_value(b,'model',0,60);
      perform veloq_private.require(exists(select 1 from veloq_private.garage where owner=uid and id=vid) or
        (select count(*) from veloq_private.garage where owner=uid)<25,'409','Shared garage is full.');
      insert into veloq_private.garage values(uid,vid,nm,mk,md) on conflict(owner,id) do update set label=excluded.label,make=excluded.make,model=excluded.model;
      return jsonb_build_object('id',vid,'label',nm,'make',mk,'model',md);
    end if;
    if method='GET' and p_path='friends' then return veloq_private.friends_json(uid); end if;
    if method='GET' and cardinality(route)=3 and route[1]='friends' and route[3] in ('profile','garage') then
      target:=veloq_private.uuid_value(route[2],'404'); lo:=least(uid,target); hi:=greatest(uid,target);
      perform veloq_private.require(exists(select 1 from veloq_private.friends f where f.a=lo and f.b=hi and f.accepted),'404','Friend profile not found.');
      if route[3]='garage' then return jsonb_build_object('vehicles',veloq_private.garage_json(target)); end if;
      return jsonb_build_object('user',veloq_private.user_json(target),'garage',veloq_private.garage_json(target));
    end if;
    if method='POST' and p_path='friends/request' then
      perform veloq_private.fields(b,array['handle']); handled:=lower(veloq_private.text_value(b,'handle',3,24));
      perform veloq_private.require(handled ~ '^[a-z0-9_]{3,24}$','400','Invalid handle.');
      select id into target from veloq_private.profiles where handle=handled;
      perform veloq_private.require(target is not null and target<>uid,'400','No eligible account with that handle.');
      lo:=least(uid,target); hi:=greatest(uid,target);
      perform veloq_private.require(not exists(select 1 from veloq_private.friends f where f.a=lo and f.b=hi),'409','Friendship or request already exists.');
      perform veloq_private.require((select count(*) from veloq_private.friends f where f.a=uid or f.b=uid)<250 and
        (select count(*) from veloq_private.friends f where f.a=target or f.b=target)<250,'409','Friend list is full.');
      insert into veloq_private.friends values(lo,hi,uid,false); return '{}'::jsonb;
    end if;
    if method='POST' and p_path='friends/accept' then
      perform veloq_private.fields(b,array['id']); target:=veloq_private.uuid_value(veloq_private.text_value(b,'id',36,36));
      update veloq_private.friends f set accepted=true where f.a=least(uid,target) and f.b=greatest(uid,target) and f.sender=target and not f.accepted;
      perform veloq_private.require(found,'404','Incoming request not found.'); return '{}'::jsonb;
    end if;
    if method='DELETE' and cardinality(route)=2 and route[1]='friends' then
      perform veloq_private.fields(b,array[]::text[]); target:=veloq_private.uuid_value(route[2]);
      delete from veloq_private.friends f where f.a=least(uid,target) and f.b=greatest(uid,target); return '{}'::jsonb;
    end if;
    if route[1]='parties' then
      select m.party into cur from veloq_private.members m join veloq_private.parties w on w.id=m.party where m.user_id=uid and w.expires_at>now_s;
      if method='GET' and p_path='parties/current' then
        return jsonb_build_object('party',case when cur is null then null else veloq_private.party_json(cur,uid,now_s) end);
      end if;
      if method='POST' and p_path='parties' then
        perform veloq_private.fields(b,array[]::text[],array['name']); perform veloq_private.require(cur is null,'409','Leave your current party first.');
        nm:=case when b?'name' then veloq_private.text_value(b,'name',1,48) else (veloq_private.user_json(uid)->>'displayName')||'''s drive' end;
        insert into veloq_private.parties(name,code,host,expires_at) values(nm,veloq_private.new_code(),uid,now_s+7200) returning id into pid;
        insert into veloq_private.members values(uid,pid); return veloq_private.party_json(pid,uid,now_s);
      end if;
      if method='GET' and cardinality(route)=3 and route[2]='preview' then
        invite:=upper(route[3]); select * into p from veloq_private.parties where code=invite and expires_at>now_s;
        perform veloq_private.require(found,'404','Invite not found or expired.');
        return jsonb_build_object('name',p.name,'host',veloq_private.user_json(p.host),'memberCount',(select count(*) from veloq_private.members where party=p.id),
         'memberNames',(select coalesce(jsonb_agg(u.name order by u.handle),'[]'::jsonb) from veloq_private.members m join veloq_private.profiles u on u.id=m.user_id where m.party=p.id),
         'expiresAt',p.expires_at);
      end if;
      if method='POST' and p_path='parties/join' then
        perform veloq_private.fields(b,array['code']); invite:=upper(veloq_private.text_value(b,'code',8,8));
        select * into p from veloq_private.parties where code=invite and expires_at>now_s;
        perform veloq_private.require(found,'404','Invite not found or expired.');
        if cur=p.id then return veloq_private.party_json(cur,uid,now_s); end if;
        perform veloq_private.require(cur is null,'409','Leave your current party first.');
        perform veloq_private.require((select count(*) from veloq_private.members where party=p.id)<12,'409','Party is full.');
        insert into veloq_private.members values(uid,p.id); return veloq_private.party_json(p.id,uid,now_s);
      end if;
      if cardinality(route)>=2 then
        pid:=veloq_private.uuid_value(route[2],'404'); perform veloq_private.require(cur=pid,'404','Party not found or expired.');
        if method='GET' and cardinality(route)=2 then return veloq_private.party_json(pid,uid,now_s); end if;
        if method='DELETE' and cardinality(route)=3 and route[3]='membership' then
          perform veloq_private.fields(b,array[]::text[]);
          if exists(select 1 from veloq_private.parties where id=pid and host=uid) then delete from veloq_private.parties where id=pid;
          else delete from veloq_private.members where user_id=uid and party=pid; end if;
          return '{}'::jsonb;
        end if;
        if method='PUT' and cardinality(route)=3 and route[3]='sharing' then
          perform veloq_private.fields(b,array['enabled']); perform veloq_private.require(jsonb_typeof(b->'enabled')='boolean','400','Invalid sharing choice.');
          sharing:=(b->>'enabled')::boolean;
          if sharing then
            insert into veloq_private.live values(uid,pid,sess,now_s+60,null,null,null)
            on conflict(user_id) do update set party=excluded.party,publisher=excluded.publisher,expires_at=excluded.expires_at,lat=null,lon=null,fix_at=null;
          else delete from veloq_private.live l where l.user_id=uid and l.party=pid; end if;
          return '{}'::jsonb;
        end if;
        if method='PUT' and cardinality(route)=3 and route[3]='location' then
          perform veloq_private.fields(b,array['lat','lon','at']);
          select * into live_row from veloq_private.live l where l.user_id=uid and l.party=pid and l.publisher=sess and l.expires_at>now_s;
          perform veloq_private.require(found,'403','Sharing is off for this device.');
          lat_v:=veloq_private.numeric_value(b,'lat',-90,90); lon_v:=veloq_private.numeric_value(b,'lon',-180,180);
          fix_v:=veloq_private.numeric_value(b,'at',now_s::numeric-30+0.001,now_s::numeric+3);
          perform veloq_private.require(live_row.fix_at is null or fix_v>live_row.fix_at,'409','A newer fix is already available.');
          update veloq_private.live l set lat=lat_v,lon=lon_v,fix_at=fix_v,expires_at=now_s+60 where l.user_id=uid;
          return '{}'::jsonb;
        end if;
      end if;
    end if;
    if method='GET' and p_path='summaries' then
      perform veloq_private.fields(q,array[]::text[],array['after']);
      perform veloq_private.require(not(q?'after') or (q->>'after') ~ '^[0-9]{1,15}$','400','Invalid cursor.');
      cursor_v:=coalesce((q->>'after')::bigint,0);
      select coalesce(jsonb_agg(res.body order by res.rev) filter(where res.idx<=100),'[]'::jsonb),
        coalesce(max(res.rev) filter(where res.idx<=100),cursor_v),count(*)>100 into items,next_cursor,more
        from (select veloq_private.summary_json(s) as body,s.rev,row_number() over(order by s.rev) as idx
          from veloq_private.summaries s where s.owner=uid and s.rev>cursor_v order by s.rev limit 101) res;
      return jsonb_build_object('items',items,'next',next_cursor,'more',more);
    end if;
    if route[1]='summaries' and cardinality(route)=2 and method in ('PUT','DELETE') then
      vid:=veloq_private.uuid_value(route[2]);
      perform veloq_private.fields(b,case when method='PUT' then array['baseRevision','startedAt','durationS','distanceM'] else array['baseRevision'] end);
      base:=veloq_private.numeric_value(b,'baseRevision',0,999999999999999);
      perform veloq_private.require(base=trunc(base),'400','Invalid revision.');
      select * into old from veloq_private.summaries where owner=uid and id=vid;
      perform veloq_private.require(base=coalesce(old.rev,0),'409','Revision conflict. Pull changes and resolve before retrying.');
      perform veloq_private.require(method<>'DELETE' or old.id is not null,'404','Summary not found.');
      perform veloq_private.require(old.id is not null or (select count(*) from veloq_private.summaries where owner=uid)<10000,'409','Summary quota reached.');
      if method='DELETE' and old.deleted then return veloq_private.summary_json(old); end if;
      select coalesce(max(s.rev),0)+1 into new_rev from veloq_private.summaries s where s.owner=uid;
      if method='PUT' then
        fix_v:=veloq_private.numeric_value(b,'startedAt',0,4102444800);
        lat_v:=veloq_private.numeric_value(b,'durationS',0,7776000); lon_v:=veloq_private.numeric_value(b,'distanceM',0,40000000);
      else fix_v:=null;lat_v:=null;lon_v:=null; end if;
      insert into veloq_private.summaries values(uid,vid,new_rev,method='DELETE',fix_v,lat_v,lon_v)
      on conflict(owner,id) do update set rev=excluded.rev,deleted=excluded.deleted,start_at=excluded.start_at,duration_s=excluded.duration_s,distance_m=excluded.distance_m
      returning * into saved;
      return veloq_private.summary_json(saved);
    end if;
    perform veloq_private.require(false,'404','Not found.');
    return '{}'::jsonb;
  exception when sqlstate 'PT400' or sqlstate 'PT401' or sqlstate 'PT403' or sqlstate 'PT404' or sqlstate 'PT409' or sqlstate 'PT413' or sqlstate 'PT429' then
    get stacked diagnostics status_code=returned_sqlstate,msg=message_text;
    perform set_config('response.status',substring(status_code from 3),true);
    return jsonb_build_object('error',msg);
  end;
end;
$$;
revoke all on all functions in schema veloq_private from public, anon, authenticated, service_role;
revoke all on function public.veloq_social(text,text,jsonb,jsonb) from public, anon, authenticated, service_role;
grant execute on function public.veloq_social(text,text,jsonb,jsonb) to authenticated;
commit;
