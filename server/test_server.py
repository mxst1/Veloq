"""Loopback HTTP integration tests with synthetic accounts/locations, no external services."""
import http.client
from contextlib import closing
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import re
import tempfile
import threading
import unittest
import uuid

from veloq_server import HTTPService, PARTY_LIFE, SESSION_LIFE, MAX_SHARED_VEHICLES, https_hostname

class API(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.path=Path(self.tmp.name)/"test.sqlite3"
        self.now=1800000000
        self.start()

    def start(self, https_host=None):
        self.server=HTTPService("127.0.0.1",0,self.path,lambda:self.now,https_host=https_host)
        self.port=self.server.server_address[1]
        self.thread=threading.Thread(target=self.server.serve_forever,kwargs={"poll_interval":.02},daemon=True)
        self.thread.start()

    def stop(self):
        self.server.shutdown(); self.thread.join()
        self.server.server_close(); self.server.service.close()

    def tearDown(self):
        self.stop(); self.tmp.cleanup()

    def req(self,method,path,body=None,token=None,expect=200,extra=None):
        con=http.client.HTTPConnection("127.0.0.1",self.port,timeout=5)
        data=None if body is None else json.dumps(body)
        hdr={"Content-Type":"application/json"}
        if token: hdr["Authorization"]="Bearer "+token
        if extra: hdr.update(extra)
        try:
            con.request(method,"/v1/"+path,data,hdr)
            res=con.getresponse(); value=json.loads(res.read())
            self.assertEqual(res.status,expect,value)
            self.assertEqual(res.getheader("Cache-Control"),"no-store")
            if expect!=200: self.assertIsInstance(value.get("error"),str)
            return value
        finally: con.close()

    def reg(self,h):
        obj=self.req("POST","register",{"handle":h,"displayName":h.capitalize(),"password":"testing-only-password"})
        self.assertEqual(set(obj),{"user","token"}); self.assertEqual(set(obj["user"]),{"handle","displayName","id"})
        return obj["token"], obj["user"]["id"]

    def party(self):
        a,aid=self.reg("alpha"); b,bid=self.reg("beta")
        p=self.req("POST","parties",{},a)
        preview=self.req("GET","parties/preview/"+p["code"],token=b)
        self.assertEqual(set(preview),{"host","name","memberCount","memberNames","expiresAt"})
        self.assertEqual(preview["memberNames"],["Alpha"])
        self.assertEqual(preview["host"]["id"],aid)
        joined=self.req("POST","parties/join",{"code":p["code"].lower()},b)
        self.assertEqual(len(joined["members"]),2)
        self.assertTrue(all(not m["sharing"] and m["location"] is None for m in joined["members"]))
        return a,aid,b,bid,p

    def test_account_auth_persistence_export_delete(self):
        a,aid=self.reg("alpha")
        self.req("POST","register",{"handle":"ALPHA","displayName":"Other","password":"testing-only-password"},expect=409)
        self.req("GET","me",expect=401)
        self.req("GET","me",token="A"*43,expect=401)
        self.req("POST","login",{"handle":"alpha","password":"not-current-password"},expect=401)
        b=self.req("POST","login",{"handle":"ALPHA","password":"testing-only-password"})["token"]
        self.assertNotEqual(a,b)
        self.req("PATCH","me",{"displayName":"My car"},a)
        self.stop(); self.start()
        self.assertEqual(self.req("GET","me",token=b)["displayName"],"My car")
        export=self.req("GET","me/export",token=a)
        self.assertEqual(set(export),{"user","summaries","friends","garage"})
        self.assertEqual(export["garage"],[])
        with closing(sqlite3.connect(self.path)) as db:
            digests={r[0] for r in db.execute("SELECT digest FROM sessions")}
            self.assertNotIn(a,digests); self.assertNotIn(b,digests)
            salt,hashed=db.execute("SELECT salt,password_hash FROM accounts").fetchone()
            self.assertEqual(len(salt),16); self.assertEqual(len(hashed),32)
        self.req("DELETE","session",token=a); self.req("GET","me",token=a,expect=401)
        self.req("DELETE","me",{"password":"not-current-password"},b,expect=403)
        self.req("DELETE","me",{"password":"testing-only-password"},b)
        self.req("GET","me",token=b,expect=401)
        self.req("POST","login",{"handle":"alpha","password":"testing-only-password"},expect=401)

    def test_friends_require_mutual_approval_and_can_revoke(self):
        a,aid=self.reg("alpha"); b,bid=self.reg("beta"); c,_=self.reg("charlie")
        self.req("POST","friends/request",{"handle":"beta"},a)
        self.assertEqual(self.req("GET","friends",token=a)["outgoing"][0]["id"],bid)
        self.assertEqual(self.req("GET","friends",token=b)["incoming"][0]["id"],aid)
        self.req("POST","friends/accept",{"id":bid},a,expect=404)
        self.req("POST","friends/accept",{"id":aid},c,expect=404)
        self.req("POST","friends/accept",{"id":aid.upper()},b)
        self.assertEqual([x["id"] for x in self.req("GET","friends",token=b)["friends"]],[aid])
        self.req("DELETE","friends/"+bid.upper(),token=a)
        self.assertEqual(self.req("GET","friends",token=b)["friends"],[])

    def test_shared_garage_private_by_default_and_friends_only(self):
        a,aid=self.reg("alpha"); b,bid=self.reg("beta"); c,_=self.reg("charlie")
        vid=str(uuid.uuid4()); own="me/garage/"+vid.upper(); profile="friends/"+aid.upper()+"/profile"
        self.assertEqual(self.req("GET","me/garage",token=a),{"vehicles":[]})
        self.req("GET",profile,token=b,expect=404)
        self.req("POST","friends/request",{"handle":"beta"},a)
        self.req("GET",profile,token=b,expect=404)
        data={"label":"  The blue car  ","make":"Example","model":"Touring"}
        for invalid in ({**data,"vin":"private"},{**data,"photo":"private"},
                        {**data,"label":"   "},{**data,"make":"x"*61},
                        {**data,"model":"x\nprivate"},{**data,"model":None}):
            self.req("PUT",own,invalid,a,expect=400)
        self.req("PUT","me/garage/not-a-uuid",data,a,expect=400)
        self.req("PUT",own,data,expect=401)
        expected={"id":vid,"label":"The blue car","make":"Example","model":"Touring"}
        self.assertEqual(self.req("PUT",own,data,a),expected)
        self.req("GET",profile,token=b,expect=404)
        self.req("POST","friends/accept",{"id":aid},b)
        self.assertEqual(self.req("GET",profile,token=b),{"user":{"id":aid,"handle":"alpha","displayName":"Alpha"},"garage":[expected]})
        self.assertEqual(self.req("GET","friends/"+aid+"/garage",token=b),{"vehicles":[expected]})
        self.req("GET",profile,token=c,expect=404)
        self.req("GET",profile,expect=401)
        self.req("PATCH","me",{"displayName":"New profile"},a)
        edited={**expected,"label":"Renamed car","make":"","model":""}
        self.assertEqual(self.req("PUT",own,{k:edited[k] for k in ("label","make","model")},a),edited)
        self.assertEqual(self.req("GET",profile,token=b)["user"]["displayName"],"New profile")
        self.assertEqual(self.req("GET",profile,token=b)["garage"],[edited])
        # Same UUID under another owner is isolated, not an overwrite.
        self.req("PUT",own,{"label":"Other person's car","make":"","model":""},b)
        self.req("DELETE",own,token=b)
        self.assertEqual(self.req("GET","me/garage",token=a)["vehicles"],[edited])
        self.stop(); self.start()
        self.assertEqual(self.req("GET","me/export",token=a)["garage"],[edited])
        self.req("DELETE",own,token=a)
        self.req("DELETE",own,token=a)
        self.assertEqual(self.req("GET",profile,token=b)["garage"],[])
        self.req("PUT",own,data,a)
        self.req("DELETE","friends/"+bid,token=a)
        self.req("GET",profile,token=b,expect=404)
        self.req("DELETE","me",{"password":"testing-only-password"},a)
        self.req("GET",profile,token=b,expect=404)
        with closing(sqlite3.connect(self.path)) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM shared_vehicles WHERE user_id=?",(aid,)).fetchone()[0],0)

    def test_shared_garage_quota_and_edit(self):
        a,_=self.reg("alpha"); body={"label":"Car","make":"","model":""}
        ids=[str(uuid.uuid4()) for _ in range(MAX_SHARED_VEHICLES)]
        for vid in ids: self.req("PUT","me/garage/"+vid,body,a)
        self.req("PUT","me/garage/"+str(uuid.uuid4()),body,a,expect=409)
        self.req("PUT","me/garage/"+ids[0],{**body,"label":"Edited"},a)
        self.assertEqual(len(self.req("GET","me/garage",token=a)["vehicles"]),MAX_SHARED_VEHICLES)
        self.req("DELETE","me/garage/"+ids[0],token=a)
        self.req("PUT","me/garage/"+str(uuid.uuid4()),body,a)

    def test_existing_v1_database_additive_garage_upgrade(self):
        a,aid=self.reg("alpha"); b,bid=self.reg("beta")
        self.req("POST","friends/request",{"handle":"beta"},a)
        self.req("POST","friends/accept",{"id":aid},b)
        self.stop()
        # Simulate the previous release's schema in this temporary fixture only.
        with closing(sqlite3.connect(self.path)) as db:
            db.execute("DROP TABLE shared_vehicles"); db.commit()
            self.assertEqual(db.execute("PRAGMA user_version").fetchone()[0],1)
        self.start()
        self.assertEqual(self.req("GET","me",token=a)["id"],aid)
        self.assertEqual(self.req("GET","friends",token=a)["friends"][0]["id"],bid)
        self.assertEqual(self.req("GET","me/garage",token=a),{"vehicles":[]})

    def test_private_https_proxy_host_is_exact_and_optional(self):
        for invalid in ("*.ts.net","https://byte.example.ts.net","byte.example.ts.net:443","byte.example.ts.net.","127.0.0.1","localhost","bad_host.ts.net","-bad.ts.net","bad..ts.net"):
            with self.assertRaises(ValueError): https_hostname(invalid)
        self.assertEqual(https_hostname("Byte.example.ts.net"),"byte.example.ts.net")
        host="byte.example.ts.net"
        a,_=self.reg("alpha")
        self.req("GET","me",token=a,extra={"Host":host},expect=400)
        self.stop(); self.start(https_host=host)
        self.assertEqual(self.server.server_address[0],"127.0.0.1")
        for allowed in (host,host.upper()+":443"):
            self.assertEqual(self.req("GET","me",token=a,extra={"Host":allowed})["handle"],"alpha")
        for invalid in (host+".attacker.test","evil."+host,host+":444","another.example.ts.net"):
            self.req("GET","me",token=a,extra={"Host":invalid},expect=400)
        self.req("GET","me",extra={"Host":host,"Tailscale-User-Login":"forged@example.test","X-Forwarded-User":"alpha"},expect=401)
        self.req("GET","me",token=a,extra={"Host":host,"Origin":"https://"+host},expect=403)

    def test_member_only_locations_stop_leave_stale(self):
        a,aid,b,bid,p=self.party(); c,_=self.reg("charlie"); path="parties/"+p["id"]
        fix={"lat":12.345,"lon":-76.543,"at":self.now}
        self.req("GET",path,token=c,expect=404)
        self.req("PUT",path+"/location",fix,c,expect=404)
        self.req("PUT",path+"/location",fix,a,expect=403)
        self.req("PUT",path+"/sharing",{"enabled":True},a)
        self.req("PUT",path+"/location",{**fix,"at":self.now-40},a,expect=400)
        self.req("PUT",path+"/location",fix,a)
        def member(t,uid):
            return next(m for m in self.req("GET",path,token=t)["members"] if m["user"]["id"]==uid)
        self.assertEqual(member(b,aid)["location"],fix)
        self.req("PUT",path+"/location",fix,a,expect=409)
        other=self.req("POST","login",{"handle":"alpha","password":"testing-only-password"})["token"]
        self.req("PUT",path+"/location",{**fix,"at":self.now+1},other,expect=403)
        self.now+=31
        self.assertIsNone(member(b,aid)["location"]); self.assertTrue(member(b,aid)["sharing"])
        self.now+=30
        self.assertFalse(member(b,aid)["sharing"])
        self.req("PUT",path+"/location",{**fix,"at":self.now},a,expect=403)
        self.req("PUT",path+"/sharing",{"enabled":True},a)
        self.req("PUT",path+"/location",{**fix,"at":self.now},a)
        self.req("PUT",path+"/sharing",{"enabled":False},a)
        self.assertIsNone(member(b,aid)["location"])
        self.req("PUT",path+"/location",{**fix,"at":self.now+1},a,expect=403)
        self.req("DELETE",path+"/membership",token=b)
        self.req("GET",path,token=b,expect=404)
        self.req("POST","parties/join",{"code":p["code"]},b)
        self.assertFalse(member(a,bid)["sharing"])
        self.req("DELETE",path+"/membership",token=a)
        self.assertIsNone(self.req("GET","parties/current",token=b)["party"])
        self.req("GET","parties/preview/"+p["code"],token=b,expect=404)

    def test_restart_forgets_live_points_and_room_expiry(self):
        a,aid,b,_,p=self.party(); path="parties/"+p["id"]
        self.req("PUT",path+"/sharing",{"enabled":True},a)
        self.req("PUT",path+"/location",{"lat":12.345,"lon":-76.543,"at":self.now},a)
        self.stop(); self.start()
        snap=self.req("GET",path,token=b)
        self.assertTrue(all(not m["sharing"] and m["location"] is None for m in snap["members"]))
        self.req("POST","parties",{},a,expect=409)
        self.now+=PARTY_LIFE
        self.assertIsNone(self.req("GET","parties/current",token=a)["party"])
        self.req("GET",path,token=a,expect=404)
        self.now+=SESSION_LIFE
        self.req("GET","me",token=b,expect=401)

    def test_invite_preview_no_live_data_and_session_account_revocation(self):
        a,aid,b,bid,p=self.party(); c,_=self.reg("charlie"); path="parties/"+p["id"]
        for token in (a,b):
            self.req("PUT",path+"/sharing",{"enabled":True},token)
            self.req("PUT",path+"/location",{"lat":12.345,"lon":-76.543,"at":self.now},token)
        preview=self.req("GET","parties/preview/"+p["code"],token=c)
        self.assertEqual(set(preview),{"host","name","memberCount","memberNames","expiresAt"})
        self.req("GET",path,token=c,expect=404)
        other=self.req("POST","login",{"handle":"alpha","password":"testing-only-password"})["token"]
        self.req("DELETE","session",token=a)
        members={m["user"]["id"]:m for m in self.req("GET",path,token=b)["members"]}
        self.assertFalse(members[aid]["sharing"])
        self.assertIsNone(members[aid]["location"])
        self.assertTrue(members[bid]["sharing"])
        self.req("DELETE","me",{"password":"testing-only-password"},b)
        remaining=self.req("GET",path,token=other)["members"]
        self.assertEqual([m["user"]["id"] for m in remaining],[aid])
        self.req("GET",path,token=b,expect=401)

    def test_account_removal_ends_host_party_and_relationships(self):
        a,aid,b,bid,p=self.party()
        self.req("POST","friends/request",{"handle":"beta"},a)
        self.req("DELETE","me",{"password":"testing-only-password"},a)
        self.assertEqual(self.req("GET","friends",token=b)["incoming"],[])
        self.assertIsNone(self.req("GET","parties/current",token=b)["party"])

    def test_private_summaries_conflict_retry_and_tombstones(self):
        a,_=self.reg("alpha"); b,_=self.reg("beta"); drive=str(uuid.uuid4()).upper(); path="summaries/"+drive
        body={"baseRevision":0,"startedAt":self.now,"durationS":60,"distanceM":100}
        self.req("PUT",path,{**body,"route":[[1,2]]},a,expect=400)
        rec=self.req("PUT",path,body,a)
        self.assertEqual(rec["revision"],1)
        self.req("PUT",path,body,a,expect=409) # write response lost: pull before retry
        self.assertEqual(self.req("GET","summaries?after=0",token=b)["items"],[])
        self.req("DELETE",path,{"baseRevision":1},b,expect=409)
        self.req("PUT",path,{**body,"distanceM":125,"baseRevision":1},a)
        delta=self.req("GET","summaries?after=1",token=a); self.assertEqual(delta["items"][0]["distanceM"],125)
        self.req("DELETE",path,{"baseRevision":1},a,expect=409)
        gone=self.req("DELETE",path,{"baseRevision":2},a)
        self.assertEqual(gone,{"id":drive.lower(),"revision":3,"deleted":True})
        self.assertEqual(self.req("GET","summaries?after=2",token=a)["items"],[gone])
        self.assertEqual(self.req("GET","me/export",token=a)["summaries"],[])

    def test_bounds_origin_and_throttles(self):
        a,_=self.reg("alpha"); self.req("GET","me",token=a,extra={"Host":"invalid.example"},expect=400)
        self.req("GET","me",token=a,extra={"Origin":"https://invalid.example"},expect=403)
        self.req("PATCH","me",{"displayName":"x"*17000},a,expect=413)
        self.req("PATCH","me",{"displayName":"x"*41},a,expect=400)
        self.req("GET","summaries?after=-1",token=a,expect=400)
        for _ in range(30): self.req("GET","parties/preview/00000000",token=a,expect=404)
        self.req("GET","parties/preview/00000000",token=a,expect=429)
        self.now+=300; self.req("GET","parties/preview/00000000",token=a,expect=404)

    def test_simultaneous_submissions_conflict_not_lost_update(self):
        a,_=self.reg("alpha"); drive=str(uuid.uuid4()); body={"baseRevision":0,"startedAt":self.now,"durationS":10,"distanceM":90}
        def send(distance):
            con=http.client.HTTPConnection("127.0.0.1",self.port,timeout=5)
            try:
                con.request("PUT","/v1/summaries/"+drive,json.dumps(dict(body,distanceM=distance)),{"Authorization":"Bearer "+a,"Content-Type":"application/json"})
                res=con.getresponse(); res.read(); return res.status
            finally: con.close()
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(send,[45,90])),[200,409])
        self.assertEqual(self.req("GET","summaries",token=a)["next"],1)

    def test_summary_pagination_is_complete_and_ordered(self):
        a,_=self.reg("alpha")
        body={"baseRevision":0,"startedAt":self.now,"durationS":1,"distanceM":0}
        for _ in range(103): self.req("PUT","summaries/"+str(uuid.uuid4()),body,a)
        page1=self.req("GET","summaries?after=0",token=a); self.assertTrue(page1["more"])
        page2=self.req("GET",f"summaries?after={page1['next']}",token=a); self.assertFalse(page2["more"])
        self.assertEqual([x['revision'] for x in page1['items']+page2['items']],list(range(1,104)))

class CommandLine(unittest.TestCase):
    def test_cli_and_swift_client_call_shapes(self):
        entry=Path(__file__).with_name("veloq_server.py")
        with tempfile.TemporaryDirectory() as td:
            with subprocess.Popen([sys.executable,"-u",str(entry),"--port","0","--db",str(Path(td)/"cli.sqlite3")],stdout=subprocess.PIPE,text=True) as proc:
                try:
                    port=int(re.search(r"127\.0\.0\.1:(\d+)",proc.stdout.readline())[1])
                    def api(method,parts,data=None,bearer=None):
                        h={"Accept":"application/json"}; raw=None
                        if data is not None: raw=json.dumps(data); h["Content-Type"]="application/json"
                        if bearer: h["Authorization"]="Bearer "+bearer
                        with closing(http.client.HTTPConnection("127.0.0.1",port,timeout=5)) as con:
                            con.request(method,"/v1/"+"/".join(parts),raw,h)
                            res=con.getresponse(); result=json.loads(res.read()); self.assertEqual(res.status,200,result); return result
                    token=api("POST",["register"],{"handle":"cli_test","displayName":"Crew host","password":"throwaway-for-test"})["token"]
                    self.assertIsNone(api("GET",["parties","current"],bearer=token)["party"])
                    p=api("POST",["parties"],{},token)
                    self.assertFalse(p["members"][0]["sharing"])
                    self.assertEqual(api("GET",["parties","preview",p["code"]],bearer=token)["memberNames"],["Crew host"])
                    api("DELETE",["parties",p["id"],"membership"],bearer=token)
                    api("DELETE",["session"],bearer=token)
                finally:
                    proc.terminate(); proc.wait(timeout=5)

if __name__=="__main__": unittest.main()

