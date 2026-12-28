"""A stand-in for Garmin's two servers, for testing sync without a real account."""
import base64
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs

ACCESS = "A" * 1800
STATE = {"total": 0.0, "refresh": "R1" + "r" * 900, "access": None, "mode": "ok", "goal": 2800.0, "raise": 0.0}

# Answers of the login server when the access token has ended.
REFUSALS = {"revoked": 401, "invalid": 400, "blocked": 403, "logindown": 503}


class Handler(BaseHTTPRequestHandler):
    def reply(self, code, body=None):
        data = json.dumps(body).encode() if body is not None else b""
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        return self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()

    def authorized(self):
        return STATE["access"] and self.headers.get("Authorization") == "Bearer " + STATE["access"]

    def note(self, text):
        print(f"{self.command} {self.path.split('/')[-1]} {text} total={STATE['total']:.0f}", flush=True)

    def do_GET(self):
        if self.path.startswith("/mode/"):
            STATE["mode"] = self.path.split("/")[-1]
            if STATE["mode"] in REFUSALS:
                STATE["access"] = None
            return self.reply(200, STATE["mode"])
        if self.path.startswith("/set/"):
            # /set/total/1500, /set/goal/3000 or /set/raise/400: a change made in Garmin Connect.
            _, _, name, value = self.path.split("/")
            STATE[name] = float(value)
            return self.reply(200, STATE[name])
        if STATE["mode"] == "slow":
            time.sleep(2)
        if not self.authorized():
            self.note("401")
            return self.reply(401)
        self.note("200")
        self.reply(200, {"valueInML": STATE["total"] or None, "goalInML": STATE["goal"] + STATE["raise"],
                         "baseGoalInML": STATE["goal"], "hydrationMeasurementUnit": "milliliter"})

    def do_PUT(self):
        raw = self.body()
        if not self.authorized():
            self.note("401")
            return self.reply(401)
        if STATE["mode"] == "down":
            self.note("503")
            return self.reply(503)
        if self.path.startswith("/goal-service/"):
            if STATE["mode"] == "nogoal":
                self.note("goal refused 400")
                return self.reply(400)
            STATE["goal"] = float(json.loads(raw)["goalValue"])
            self.note(f"goal {raw}")
            return self.reply(200, {"goalType": "HYDRATION", "goalValue": STATE["goal"]})
        STATE["total"] += json.loads(raw)["valueInML"]
        self.note(f"saved {raw}")
        if STATE["mode"] == "lost":
            STATE["mode"] = "ok"
            print("  (reply dropped)", flush=True)
            self.close_connection = True
            return self.connection.close()
        self.reply(200, {"valueInML": STATE["total"]})

    def do_POST(self):
        form = {key: value[0] for key, value in parse_qs(self.body()).items()}
        basic = "Basic " + base64.b64encode(b"TEST_CLIENT:").decode()
        good = (self.headers.get("Authorization") == basic and form.get("refresh_token") == STATE["refresh"]
                and form.get("grant_type") == "refresh_token" and STATE["mode"] not in REFUSALS)
        if not good:
            code = REFUSALS.get(STATE["mode"], 401)
            self.note(f"refused {code}")
            return self.reply(code)
        STATE["refresh"] = "R2" + "s" * 900
        STATE["access"] = ACCESS
        self.note("renewed")
        self.reply(200, {"access_token": STATE["access"], "refresh_token": STATE["refresh"], "expires_in": 3600})

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 8765), Handler).serve_forever()
