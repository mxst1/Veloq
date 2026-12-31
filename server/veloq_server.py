"""Private, single-process Veloq development service. Python 3.11+, standard library."""
from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import math
import os
from pathlib import Path
import re
import secrets
import sqlite3
import sys
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

HOUR = 3600
SESSION_LIFE = 7 * 24 * HOUR
PARTY_LIFE = 2 * HOUR
LIVE_LEASE = 60
FIX_LIFE = 30
MAX_MEMBERS = 12
MAX_SHARED_VEHICLES = 25
MAX_BODY = 16384
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
HANDLE = re.compile(r"[a-z0-9_]{3,24}\Z")
ID = re.compile(r"[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\Z")
DNS_LABEL = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\Z")

SCHEMA = """
CREATE TABLE IF NOT EXISTS accounts (
 id TEXT PRIMARY KEY, handle TEXT NOT NULL UNIQUE, name TEXT NOT NULL,
 salt BLOB NOT NULL, password_hash BLOB NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions (
 digest TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES accounts ON DELETE CASCADE,
 expires REAL NOT NULL, created REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_session_user ON sessions(user_id);
CREATE TABLE IF NOT EXISTS friends (
 a TEXT NOT NULL REFERENCES accounts ON DELETE CASCADE, b TEXT NOT NULL REFERENCES accounts ON DELETE CASCADE,
 sender TEXT NOT NULL, accepted INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(a,b), CHECK(a<b)
);
CREATE INDEX IF NOT EXISTS ix_friend_b ON friends(b);
CREATE TABLE IF NOT EXISTS shared_vehicles (
 user_id TEXT NOT NULL REFERENCES accounts ON DELETE CASCADE, id TEXT NOT NULL,
 label TEXT NOT NULL, make TEXT NOT NULL, model TEXT NOT NULL,
 PRIMARY KEY(user_id,id)
);
CREATE TABLE IF NOT EXISTS parties (
 id TEXT PRIMARY KEY, name TEXT NOT NULL, code TEXT UNIQUE NOT NULL,
 host TEXT NOT NULL REFERENCES accounts ON DELETE CASCADE, expires REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS members (
 user_id TEXT PRIMARY KEY REFERENCES accounts ON DELETE CASCADE,
 party TEXT NOT NULL REFERENCES parties ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS ix_members_party ON members(party);
CREATE TABLE IF NOT EXISTS summaries (
 user_id TEXT NOT NULL REFERENCES accounts ON DELETE CASCADE, id TEXT NOT NULL, rev INTEGER NOT NULL,
 deleted INTEGER NOT NULL, start REAL, duration REAL, distance REAL, PRIMARY KEY(user_id,id)
);
CREATE UNIQUE INDEX IF NOT EXISTS ix_summary_cursor ON summaries(user_id,rev);
"""

class Problem(Exception):
    def __init__(self, status, message):
        self.status = status
        super().__init__(message)

def require(value, status, msg):
    if not value:
        raise Problem(status, msg)

def new_id():
    return str(uuid.uuid4())

def value_text(b, key, size):
    s = b.get(key)
    require(isinstance(s, str), 400, f"Invalid {key}.")
    s = s.strip()
    require(1 <= len(s) <= size and s.isprintable(), 400, f"Invalid {key}.")
    return s

def optional_text(b, key, size):
    s = b.get(key)
    require(isinstance(s, str), 400, f"Invalid {key}.")
    s = s.strip()
    require(len(s) <= size and (not s or s.isprintable()), 400, f"Invalid {key}.")
    return s

def handle_of(b):
    s = value_text(b, "handle", 24).lower()
    require(HANDLE.fullmatch(s), 400, "Handle must be 3–24 ASCII letters, numbers or underscores.")
    return s

def password_of(b):
    s = b.get("password")
    require(isinstance(s, str) and 12 <= len(s) <= 128, 400, "Password must be 12–128 characters.")
    return s.encode("utf-8")

def fields(b, required=(), optional=()):
    require(isinstance(b, dict) and set(required) <= b.keys() <= set(required) | set(optional),
            400, "Unexpected or missing fields.")

def number(b, key, low, high):
    v = b.get(key)
    require(type(v) in (float, int) and low <= v <= high and math.isfinite(v), 400, f"Invalid {key}.")
    return float(v)

def pw_hash(pw, salt):
    return hashlib.scrypt(pw, salt=salt, n=32768, r=8, p=1, maxmem=96*1024*1024, dklen=32)

def public(row):
    return {"id":row["id"], "handle":row["handle"], "displayName":row["name"]}

def https_hostname(value):
    """Explicit DNS hostname for a trusted, private HTTPS reverse proxy.

    This accepts no wildcard, IP address, URL, port, or trailing dot. The
    listener remains loopback-only and does not trust forwarded identity.
    """
    name=value.lower()
    labels=name.split(".")
    if not (1 <= len(name) <= 253 and len(labels)>=2 and all(DNS_LABEL.fullmatch(s) for s in labels)
            and any("a"<=ch<="z" for ch in labels[-1])):
        raise ValueError("HTTPS host must be an exact fully qualified DNS hostname.")
    return name

class Service:
    def __init__(self, path, clock=time.time):
        self.clock = clock
        self.lock = threading.RLock()
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.db.execute("PRAGMA foreign_keys = ON")
        self.db.execute("PRAGMA secure_delete = ON")
        ver = self.db.execute("PRAGMA user_version").fetchone()[0]
        if ver not in (0, 1):
            self.db.close()
            raise ValueError("Unsupported Veloq database schema. Use a compatible server.")
        self.db.executescript(SCHEMA)
        self.db.execute("PRAGMA user_version=1")
        self.db.commit()
        self.live = {}  # (party, user) -> [session digest, expires, latest point | None]
        self.rates = {} # window start/count, per socket peer or auth session, bounded below
        self.last_purge = float("-inf")
        self.dummy_salt = secrets.token_bytes(16)
        self.dummy_hash = pw_hash(b"nonexistent-user-password", self.dummy_salt)

    def close(self):
        with self.lock:
            self.db.close()
            self.live.clear()

    def one(self, sql, args=()):
        return self.db.execute(sql,args).fetchone()

    def limit(self, key, maximum, window):
        now = self.clock()
        started, count = self.rates.get(key,(now,0))
        if now >= started + window: started, count = now, 0
        require(count < maximum, 429, "Too many requests. Try again later.")
        if key not in self.rates and len(self.rates) >= 4096:
            raise Problem(429, "Service busy.")
        self.rates[key] = (started,count+1)

    def purge(self):
        now = self.clock()
        self.db.execute("DELETE FROM parties WHERE expires<=?",(now,))
        self.db.execute("DELETE FROM sessions WHERE expires<=?",(now,))
        for key,(digest,until,fix) in list(self.live.items()):
            if until <= now or not self.one("SELECT 1 FROM members m JOIN sessions s ON s.user_id=m.user_id WHERE m.party=? AND m.user_id=? AND s.digest=?",(*key,digest)):
                del self.live[key]
            elif fix and fix["at"] <= now-FIX_LIFE:
                self.live[key][2] = None
        if now-self.last_purge >= 60:
            self.rates = {k:v for k,v in self.rates.items() if now-v[0]<3600}
            self.last_purge = now

    def session(self, uid):
        token = secrets.token_urlsafe(32)
        digest = hashlib.sha256(token.encode("ascii")).hexdigest()
        now = self.clock()
        # Bound sessions per account; signing out clears the publisher for that session.
        self.db.execute("DELETE FROM sessions WHERE user_id=? AND digest NOT IN (SELECT digest FROM sessions WHERE user_id=? ORDER BY created DESC LIMIT 7)",(uid,uid))
        self.db.execute("INSERT INTO sessions VALUES(?,?,?,?)",(digest,uid,now+SESSION_LIFE,now))
        return {"token":token,"user":self.user(uid)}

    def user(self, uid):
        return public(self.one("SELECT id,handle,name FROM accounts WHERE id=?",(uid,)))

    def auth(self, bearer):
        require(isinstance(bearer,str) and re.fullmatch(r"Bearer [A-Za-z0-9_-]{43}",bearer),401,"Sign in again.")
        digest = hashlib.sha256(bearer[7:].encode("ascii")).hexdigest()
        row=self.one("SELECT user_id FROM sessions WHERE digest=? AND expires>?",(digest,self.clock()))
        require(row,401,"Sign in again.")
        return row[0],digest

    def friends(self, uid):
        result = {"friends":[], "incoming":[], "outgoing":[]}
        for row in self.db.execute("SELECT f.sender,f.accepted,u.id,u.name,u.handle FROM friends f JOIN accounts u ON u.id=CASE WHEN f.a=? THEN f.b ELSE f.a END WHERE f.a=? OR f.b=? ORDER BY u.handle",(uid,uid,uid)):
            key = "friends" if row["accepted"] else ("outgoing" if row["sender"] == uid else "incoming")
            result[key].append(public(row))
        return result

    @staticmethod
    def shared_vehicle(row):
        return {k:row[k] for k in ("id","label","make","model")}

    def garage(self, uid):
        return [self.shared_vehicle(row) for row in self.db.execute(
            "SELECT id,label,make,model FROM shared_vehicles WHERE user_id=? ORDER BY label COLLATE NOCASE,id",(uid,))]

    def party(self, pid, uid):
        r = self.one("SELECT p.* FROM parties p JOIN members m ON m.party=p.id WHERE p.id=? AND m.user_id=?",(pid,uid))
        require(r,404,"Party not found or expired.")
        members=[]
        for u in self.db.execute("SELECT u.id,u.name,u.handle FROM members m JOIN accounts u ON u.id=m.user_id WHERE m.party=? ORDER BY u.handle",(pid,)):
            state=self.live.get((pid,u["id"]))
            members.append({"user":public(u),"sharing":bool(state),"location": state[2] if state else None})
        return {"id":pid,"name":r["name"],"hostID":r["host"],"code":r["code"],"expiresAt":r["expires"],"members":members}

    def by_code(self,code):
        require(isinstance(code,str) and len(code)==8,404,"Invite not found or expired.")
        r=self.one("SELECT * FROM parties WHERE code=?",(code.upper(),))
        require(r,404,"Invite not found or expired.")
        return r

    def dispatch(self,method,path,query,b,bearer,peer):
        require(path.startswith("/v1/"),404,"Not found.")
        route=path[4:].split("/")
        with self.lock, self.db:
            self.purge()
            self.limit(("all",peer),600,60)
            if method=="POST" and route in (["register"],["login"]):
                self.limit(("auth",peer),40,300)
                if route==["register"]:
                    fields(b,("handle","displayName","password"))
                    h=handle_of(b); n=value_text(b,"displayName",40); pw=password_of(b)
                    require(not self.one("SELECT 1 FROM accounts WHERE handle=?",(h,)),409,"Handle unavailable.")
                    uid=new_id(); salt=secrets.token_bytes(16)
                    self.db.execute("INSERT INTO accounts VALUES(?,?,?,?,?)",(uid,h,n,salt,pw_hash(pw,salt)))
                else:
                    fields(b,("handle","password"))
                    h=handle_of(b); pw=password_of(b)
                    row=self.one("SELECT id,salt,password_hash FROM accounts WHERE handle=?",(h,))
                    expected=row[2] if row else self.dummy_hash
                    check=pw_hash(pw,row[1] if row else self.dummy_salt)
                    require(hmac.compare_digest(expected,check) and row,401,"Incorrect handle or password.")
                    uid=row[0]
                return self.session(uid)
            uid,digest=self.auth(bearer)
            if method=="GET" and route==["me"]: return self.user(uid)
            if method=="PATCH" and route==["me"]:
                fields(b,("displayName",)); n=value_text(b,"displayName",40)
                self.db.execute("UPDATE accounts SET name=? WHERE id=?",(n,uid))
                return self.user(uid)
            if method=="DELETE" and route==["session"]:
                fields(b)
                self.db.execute("DELETE FROM sessions WHERE digest=?",(digest,))
                self.live={key:s for key,s in self.live.items() if s[0]!=digest}
                return {}
            if method=="GET" and route==["me","export"]:
                return {"user":self.user(uid),"friends":self.friends(uid),
                        "garage":self.garage(uid),
                        "summaries":[self.summary(row) for row in self.db.execute("SELECT * FROM summaries WHERE user_id=? AND deleted=0 ORDER BY rev",(uid,))]}
            if route[:2]==["me","garage"]:
                if method=="GET" and len(route)==2:
                    return {"vehicles":self.garage(uid)}
                if method in ("PUT","DELETE") and len(route)==3:
                    self.limit(("garage",uid),60,300)
                    vid=route[2].lower(); require(ID.fullmatch(vid),400,"Invalid vehicle identifier.")
                    if method=="DELETE":
                        fields(b)
                        self.db.execute("DELETE FROM shared_vehicles WHERE user_id=? AND id=?",(uid,vid))
                        return {}
                    fields(b,("label","make","model"))
                    label=value_text(b,"label",60); make=optional_text(b,"make",60); model=optional_text(b,"model",60)
                    if not self.one("SELECT 1 FROM shared_vehicles WHERE user_id=? AND id=?",(uid,vid)):
                        require(self.one("SELECT COUNT(*) FROM shared_vehicles WHERE user_id=?",(uid,))[0]<MAX_SHARED_VEHICLES,409,"Shared garage is full.")
                    self.db.execute("INSERT INTO shared_vehicles VALUES(?,?,?,?,?) ON CONFLICT(user_id,id) DO UPDATE SET label=excluded.label,make=excluded.make,model=excluded.model",(uid,vid,label,make,model))
                    return {"id":vid,"label":label,"make":make,"model":model}
            if method=="DELETE" and route==["me"]:
                fields(b,("password",)); self.limit(("delete",uid),10,300)
                row=self.one("SELECT salt,password_hash FROM accounts WHERE id=?",(uid,))
                require(hmac.compare_digest(pw_hash(password_of(b),row[0]),row[1]),403,"Incorrect password.")
                self.db.execute("DELETE FROM accounts WHERE id=?",(uid,)); self.purge(); return {}
            if route and route[0]=="friends":
                if method=="GET" and len(route)==1: return self.friends(uid)
                if method=="GET" and len(route)==3 and route[2] in ("profile","garage"):
                    target=route[1].lower()
                    a,c=sorted((uid,target))
                    require(ID.fullmatch(target) and self.one("SELECT 1 FROM friends WHERE a=? AND b=? AND accepted=1",(a,c)),404,"Friend profile not found.")
                    vehicles=self.garage(target)
                    return {"user":self.user(target),"garage":vehicles} if route[2]=="profile" else {"vehicles":vehicles}
                self.limit(("friends",uid),60,300)
                if method=="POST" and route==["friends","request"]:
                    fields(b,("handle",)); target=self.one("SELECT id FROM accounts WHERE handle=?",(handle_of(b),))
                    require(target and target[0]!=uid,400,"No eligible account with that handle.")
                    target=target[0]; a,c=sorted((uid,target))
                    require(not self.one("SELECT 1 FROM friends WHERE a=? AND b=?",(a,c)),409,"Friendship or request already exists.")
                    for check_uid in (uid,target):
                        require(self.one("SELECT COUNT(*) FROM friends WHERE a=? OR b=?",(check_uid,check_uid))[0]<250,409,"Friend list is full.")
                    self.db.execute("INSERT INTO friends VALUES(?,?,?,0)",(a,c,uid)); return {}
                if method=="POST" and route==["friends","accept"]:
                    fields(b,("id",)); target=value_text(b,"id",36).lower(); a,c=sorted((uid,target))
                    require(self.db.execute("UPDATE friends SET accepted=1 WHERE a=? AND b=? AND sender=? AND accepted=0",(a,c,target)).rowcount,404,"Incoming request not found.")
                    return {}
                if method=="DELETE" and len(route)==2:
                    fields(b); a,c=sorted((uid,route[1].lower())); self.db.execute("DELETE FROM friends WHERE a=? AND b=?",(a,c)); return {}
            if route and route[0]=="parties":
                current=self.one("SELECT party FROM members WHERE user_id=?",(uid,))
                if method=="GET" and route==["parties","current"]:
                    return {"party": self.party(current[0],uid) if current else None}
                if method=="POST" and len(route)==1:
                    fields(b,(),("name",)); self.limit(("create",uid),12,300)
                    require(not current,409,"Leave your current party first.")
                    name=value_text(b,"name",48) if "name" in b else self.user(uid)["displayName"]+"'s drive"
                    pid=new_id()
                    while True:
                        code="".join(secrets.choice(CODE_ALPHABET) for _ in range(8))
                        if not self.one("SELECT 1 FROM parties WHERE code=?",(code,)): break
                    self.db.execute("INSERT INTO parties VALUES(?,?,?,?,?)",(pid,name,code,uid,self.clock()+PARTY_LIFE))
                    self.db.execute("INSERT INTO members VALUES(?,?)",(uid,pid))
                    return self.party(pid,uid)
                if method=="GET" and len(route)==3 and route[1]=="preview":
                    self.limit(("codes",uid),30,300)
                    p=self.by_code(route[2])
                    names=[r[0] for r in self.db.execute("SELECT u.name FROM members m JOIN accounts u ON u.id=m.user_id WHERE m.party=? ORDER BY u.handle",(p["id"],))]
                    return {"name":p["name"],"host":self.user(p["host"]),"memberCount":len(names),"memberNames":names,"expiresAt":p["expires"]}
                if method=="POST" and route==["parties","join"]:
                    fields(b,("code",)); self.limit(("codes",uid),30,300); p=self.by_code(b["code"]); pid=p["id"]
                    if current and current[0]==pid: return self.party(pid,uid)
                    require(not current,409,"Leave your current party first.")
                    require(self.one("SELECT COUNT(*) FROM members WHERE party=?",(pid,))[0]<MAX_MEMBERS,409,"Party is full.")
                    self.db.execute("INSERT INTO members VALUES(?,?)",(uid,pid)); return self.party(pid,uid)
                if len(route)>=2:
                    pid=route[1].lower()
                    require(current and current[0]==pid,404,"Party not found or expired.")
                    if method=="GET" and len(route)==2: return self.party(pid,uid)
                    if method=="DELETE" and route[2:]==["membership"]:
                        fields(b); self.live.pop((pid,uid),None)
                        if self.one("SELECT host FROM parties WHERE id=?",(pid,))[0]==uid:
                            self.db.execute("DELETE FROM parties WHERE id=?",(pid,))
                            self.live={k:v for k,v in self.live.items() if k[0]!=pid}
                        else: self.db.execute("DELETE FROM members WHERE user_id=?",(uid,))
                        return {}
                    if method=="PUT" and route[2:]==["sharing"]:
                        fields(b,("enabled",)); require(type(b["enabled"]) is bool,400,"Invalid sharing choice.")
                        if b["enabled"]: self.live[(pid,uid)]=[digest,self.clock()+LIVE_LEASE,None]
                        else: self.live.pop((pid,uid),None)
                        return {}
                    if method=="PUT" and route[2:]==["location"]:
                        fields(b,("lat","lon","at")); state=self.live.get((pid,uid))
                        require(state and state[0]==digest,403,"Sharing is off for this device.")
                        lat=number(b,"lat",-90,90); lon=number(b,"lon",-180,180); now=self.clock()
                        at=number(b,"at",now-FIX_LIFE+0.001,now+3)
                        require(not state[2] or at>state[2]["at"],409,"A newer fix is already available.")
                        state[1:]=[now+LIVE_LEASE,{"lat":lat,"lon":lon,"at":at}]
                        return {}
            if route and route[0]=="summaries":
                if method=="GET" and len(route)==1:
                    after=query.get("after",["0"])
                    require(len(after)==1 and re.fullmatch(r"[0-9]{1,15}",after[0]),400,"Invalid cursor.")
                    rows=list(self.db.execute("SELECT * FROM summaries WHERE user_id=? AND rev>? ORDER BY rev LIMIT 101",(uid,int(after[0]))))
                    return {"items":[self.summary(r) for r in rows[:100]],"next":rows[min(len(rows),100)-1]["rev"] if rows else int(after[0]),"more":len(rows)>100}
                if len(route)==2 and method in ("PUT","DELETE"):
                    sid=route[1].lower(); require(ID.fullmatch(sid),400,"Invalid drive identifier.")
                    specs=("baseRevision","startedAt","durationS","distanceM") if method=="PUT" else ("baseRevision",)
                    fields(b,specs)
                    base=b["baseRevision"]; require(type(base) is int and 0<=base<10**15,400,"Invalid revision.")
                    old=self.one("SELECT rev,deleted FROM summaries WHERE user_id=? AND id=?",(uid,sid))
                    require(base==(old[0] if old else 0),409,"Revision conflict. Pull changes and resolve before retrying.")
                    require(method!="DELETE" or old,404,"Summary not found.")
                    if not old: require(self.one("SELECT COUNT(*) FROM summaries WHERE user_id=?",(uid,))[0]<10000,409,"Summary quota reached.")
                    if method=="DELETE" and old[1]: return {"id":sid,"revision":base,"deleted":True}
                    rev=self.one("SELECT COALESCE(MAX(rev),0)+1 FROM summaries WHERE user_id=?",(uid,))[0]
                    vals=(number(b,"startedAt",0,4102444800),number(b,"durationS",0,90*86400),number(b,"distanceM",0,40_000_000)) if method=="PUT" else (None,None,None)
                    self.db.execute("INSERT OR REPLACE INTO summaries VALUES(?,?,?,?,?,?,?)",(uid,sid,rev,int(method=="DELETE"),*vals))
                    return self.summary(self.one("SELECT * FROM summaries WHERE user_id=? AND id=?",(uid,sid)))
            raise Problem(404,"Not found.")

    @staticmethod
    def summary(r):
        x={"id":r["id"],"revision":r["rev"],"deleted":bool(r["deleted"])}
        if not r["deleted"]: x.update(startedAt=r["start"],durationS=r["duration"],distanceM=r["distance"])
        return x

class Handler(BaseHTTPRequestHandler):
    server_version = "VeloqDev"
    sys_version = ""
    protocol_version = "HTTP/1.0"

    def setup(self):
        super().setup()
        self.connection.settimeout(8)

    def log_message(self, *args):
        # Never log paths, codes, tokens, payloads, addresses or handles.
        pass

    def respond(self, status, obj):
        content=json.dumps(obj,allow_nan=False,separators=(",",":"),ensure_ascii=True).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json; charset=utf-8")
        self.send_header("Cache-Control","no-store")
        self.send_header("Referrer-Policy","no-referrer")
        self.send_header("X-Content-Type-Options","nosniff")
        self.send_header("Content-Length",str(len(content)))
        if status == 429: self.send_header("Retry-After","60")
        self.end_headers()
        self.wfile.write(content)

    def run_request(self):
        try:
            hosts=self.headers.get_all("Host",[])
            require(len(hosts)==1 and hosts[0].lower() in self.server.allowed_hosts,400,"Invalid service host.")
            require(not self.headers.get("Origin") and not self.headers.get("Sec-Fetch-Site"),403,"Native client only.")
            require(not self.headers.get("Transfer-Encoding"),400,"Chunked uploads are not accepted.")
            lengths=self.headers.get_all("Content-Length",[])
            require(len(lengths)<=1 and (not lengths or re.fullmatch(r"[0-9]{1,9}",lengths[0])),400,"Invalid content length.")
            count=int(lengths[0]) if lengths else 0
            require(count<=MAX_BODY,413,"Payload too large.")
            require(len(self.path)<=512 and self.path.startswith("/v1/"),404,"Not found.")
            url=urlsplit(self.path)
            require(not url.netloc and not url.scheme and not url.fragment,400,"Invalid request path.")
            require(not url.query or (self.command=="GET" and url.path=="/v1/summaries"),400,"Unexpected query.")
            query=parse_qs(url.query,strict_parsing=True,max_num_fields=2,keep_blank_values=True)
            require(set(query)<= {"after"},400,"Unexpected query field.")
            body={}
            if count:
                require(self.command!="GET" and self.headers.get_content_type()=="application/json",415,"Use application/json.")
                data=self.rfile.read(count)
                require(len(data)==count,400,"Incomplete JSON.")
                def unique(pairs):
                    o={}
                    for k,v in pairs:
                        require(k not in o,400,"Repeated JSON key."); o[k]=v
                    return o
                body=json.loads(data.decode("utf-8"),object_pairs_hook=unique)
                require(isinstance(body,dict),400,"Expected a JSON object.")
            auths=self.headers.get_all("Authorization",[])
            require(len(auths)<=1,400,"Ambiguous authorization.")
            result=self.server.service.dispatch(self.command,url.path,query,body,auths[0] if auths else None,self.client_address[0])
            self.respond(200,result)
        except Problem as e:
            self.respond(e.status,{"error":str(e)})
        except (ValueError,UnicodeError,RecursionError):
            self.respond(400,{"error":"Invalid request."})
        except (TimeoutError, BrokenPipeError, ConnectionResetError):
            self.close_connection=True
        except sqlite3.Error:
            self.respond(503,{"error":"Temporary storage error. Try again later."})

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = run_request

class HTTPService(ThreadingHTTPServer):
    daemon_threads=True
    allow_reuse_address=True

    def __init__(self, host, port, path, clock=time.time, https_host=None):
        if host != "127.0.0.1":
            raise ValueError("Veloq's dev service binds only to IPv4 loopback.")
        proxy_host=https_hostname(https_host) if https_host is not None else None
        super().__init__((host,port), Handler)
        self.service=Service(path,clock)
        self.slots=threading.BoundedSemaphore(12)
        p=self.server_address[1]
        self.allowed_hosts={f"localhost:{p}", f"127.0.0.1:{p}"}
        if proxy_host is not None:
            self.allowed_hosts.update((proxy_host,proxy_host+":443"))
        self.last_sweep=0

    def service_actions(self):
        now=time.monotonic()
        if now-self.last_sweep>=1:
            self.last_sweep=now
            with self.service.lock,self.service.db: self.service.purge()

    def process_request(self,request,addr):
        if not self.slots.acquire(blocking=False):
            request.close()
            return
        try: super().process_request(request,addr)
        except BaseException:
            self.slots.release()
            raise

    def process_request_thread(self,request,addr):
        try: super().process_request_thread(request,addr)
        finally: self.slots.release()

    def handle_error(self,request,client_address):
        # No identifiers in logs (including sent HTTP request paths).
        pass

def default_db():
    if sys.platform == "win32":
        root=Path(os.environ.get("LOCALAPPDATA", str(Path.home()/"AppData"/"Local")))
    elif sys.platform == "darwin":
        root=Path.home()/"Library"/"Application Support"
    else:
        root=Path(os.environ.get("XDG_DATA_HOME", str(Path.home()/".local"/"share")))
    return root/"VeloqDev"/"veloq.sqlite3"

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--port",type=int,default=8765)
    p.add_argument("--db",type=Path,default=default_db())
    p.add_argument("--https-host",help="Exact DNS hostname of an access-restricted HTTPS proxy, if it preserves Host.")
    args=p.parse_args()
    if args.https_host is not None:
        try: args.https_host=https_hostname(args.https_host)
        except ValueError as e: p.error(str(e))
    args.db.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    if os.name=="posix": os.umask(0o077)
    srv=HTTPService("127.0.0.1",args.port,str(args.db),https_host=args.https_host)
    print(f"Veloq development service: http://127.0.0.1:{srv.server_address[1]}/v1 (Ctrl+C to stop).", flush=True)
    try: srv.serve_forever()
    except KeyboardInterrupt: pass
    finally: srv.server_close(); srv.service.close()

if __name__=="__main__": main()


