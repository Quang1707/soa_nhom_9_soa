"""Run TR01–TR22 on the named local Compose stack. Requires Python 3, Docker and Node."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
from urllib.request import Request, urlopen
from urllib.error import HTTPError
import uuid

parser = argparse.ArgumentParser()
parser.add_argument("--project", default="th9-10-proof")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
os.chdir(root)
prefix = "tr-" + uuid.uuid4().hex[:8]
out = root / "docs/test/th9-th10-results" / prefix
out.mkdir(parents=True)
collection = root / "docs/test/th9-th10.postman_collection.json"
base = "http://127.0.0.1:8080"
results = []
def compose(*argv):
    return subprocess.check_output(["docker", "compose", "-p", args.project, *argv], encoding="utf-8", errors="replace").strip()

def sql(service, query):
    return compose("exec", "-T", service+"-db", "psql", "-U", "postgres", "-d", service+"_db", "-v", "ON_ERROR_STOP=1", "-tAc", query)

def http(path, body=None, token=None):
    headers = {"Content-Type":"application/json"}
    if token:
        headers["Authorization"] = "Bearer "+token
    req = Request(base+path, headers=headers, data=json.dumps(body).encode() if body else None)
    try:
        with urlopen(req,timeout=18) as res:
            return res.status, json.load(res)
    except HTTPError as err:
        return err.code, json.load(err)

def wait_services(*services):
    for svc in services:
        cid = compose("ps","-q",svc)
        for _ in range(90):
            health = subprocess.check_output(["docker","inspect","-f","{{.State.Health.Status}}",cid],text=True).strip()
            if health=="healthy":
                break
            time.sleep(2)
        else:
            raise RuntimeError(svc+" did not recover")

fixtures = ["happy","missingStudent","missingCourse","advanced","profile","course","classOk","paid","declined","delayedPay","offPay","offCourse","offClass","slow","profileDown"]
variables = {"baseUrl":base,"prefix":prefix}
for fixture in fixtures:
    code = prefix+"-"+fixture
    variables["id_"+fixture] = str(uuid.UUID(bytes=hashlib.md5(("SV001:"+code).encode()).digest(),version=3))
    course = "SOA-ADV" if fixture=="advanced" else "JAVA-SOA"
    sql("class",f"INSERT INTO classes VALUES ('{code}','{course}',1)")
sql("payment","INSERT INTO declined_charges VALUES ('"+variables["id_declined"]+"')")
status,login = http("/api/v1/auth/login",{"username":"admin01","password":os.environ.get("DEMO_PASSWORD","DemoPassword123!")})
if status!=200:
    raise RuntimeError("Demo login failed")
variables["token"] = login["accessToken"]

def snapshot():
    predicate = f"class_code LIKE '{prefix}-%'"
    return {
        "enrollments": sql("enrollment","SELECT class_code,student_id,status,id FROM enrollments WHERE "+predicate+" ORDER BY class_code"),
        "seats": sql("class","SELECT class_code,count(*) FROM reservations WHERE "+predicate+" GROUP BY class_code ORDER BY class_code"),
        "payments": sql("payment","SELECT enrollment_id,amount FROM payments WHERE enrollment_id IN ("+",".join("'"+v+"'" for k,v in variables.items() if k.startswith("id_"))+") ORDER BY enrollment_id")
    }

def phase(name):
    before = snapshot()
    with tempfile.TemporaryDirectory() as temp:
        env = Path(temp)/"env.json"
        env.write_text(json.dumps({"values":[{"key":k,"value":v,"enabled":True} for k,v in variables.items()]}))
        raw = Path(temp)/"raw.json"
        cmd = [shutil.which("npx.cmd") or "npx","--yes","newman@6.2.1","run",str(collection),"-e",str(env),"--folder",name,"--reporters","json","--reporter-json-export",str(raw),"--timeout-request","18000"]
        proc = subprocess.run(cmd)
        if not raw.exists():
            raise RuntimeError("Newman did not produce a report")
        run = json.loads(raw.read_text("utf-8"))["run"]
        for case in run["executions"]:
            res = case.get("response",{})
            payload = bytes(res.get("stream",{}).get("data",[])).decode(errors="replace")
            failed = [a["assertion"] for a in case.get("assertions",[]) if a.get("error")]
            passed = bool(res and case.get("assertions")) and not failed
            results.append(dict(case=case["item"]["name"],phase=name,http=res.get("code"),ms=res.get("responseTime"),response=payload,status="PASS" if passed else "FAIL",errors=failed))
        if proc.returncode and not any(r["status"]=="FAIL" for r in results if r["phase"]==name):
            raise RuntimeError("Newman script failed in "+name)
    (out/(name+"-database.json")).write_text(json.dumps({"before":before,"after":snapshot()},indent=2))
    (out/"execution.json").write_text(json.dumps(results,ensure_ascii=False,indent=2),"utf-8")
    print(name,[r["status"] for r in results if r["phase"]==name],flush=True)

phase("normal")
for name,service,action in [("course-down","course-service","stop"),("class-down","class-service","stop"),("course-slow","course-service","pause"),("payment-slow","payment-service","pause"),("payment-down","payment-service","stop")]:
    compose(action,service)
    try:
        phase(name)
        (out/(name+"-state.txt")).write_text(compose("ps","-a",service))
    finally:
        compose("start" if action=="stop" else "unpause",service)
        wait_services(service)
phase("recovery")
# Check both load-balanced Profile replicas are unavailable, then repeat the same enrollment.
services = ["profile-service","profile-service-2"]
payload = {"studentId":"SV001","courseCode":"JAVA-SOA","classCode":prefix+"-profileDown"}
compose("stop",*services)
try:
    code,rejected = http("/api/v1/enrollments",payload,variables["token"])
    during = snapshot()
finally:
    compose("start",*services)
    wait_services(*services)
for _ in range(45):
    recovered,record = http("/api/v1/enrollments",payload,variables["token"])
    if recovered==200:
        break
    time.sleep(2)
passed = code==503 and rejected.get("code")=="PROFILE_UNAVAILABLE" and payload["classCode"] not in during["enrollments"] and recovered==200 and record.get("status")=="ENROLLED"
(out/"student-recovery.json").write_text(json.dumps(dict(during=during,outage=code,error=rejected,recovered=recovered,after=record,passed=passed),indent=2))
(out/"provider-traces.txt").write_text("\n".join(line for line in compose("logs","--no-color","enrollment-service","course-service","class-service","payment-service","profile-service","profile-service-2","audit-notification-service").splitlines() if "correlationId="+prefix in line),"utf-8")
print(out)
raise SystemExit(0 if passed and len(results)==22 and all(r["status"]=="PASS" for r in results) else 1)
