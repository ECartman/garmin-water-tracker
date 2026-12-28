import sys, time, datetime
sys.path.insert(0, sys.argv[1])
import mock_garmin as m
m.STATE["access"] = m.ACCESS
note = m.Handler.note
def timed(self, text):
    print(datetime.datetime.now().strftime("%H:%M:%S.%f")[:-3], end=" ")
    note(self, text)
m.Handler.note = timed
m.ThreadingHTTPServer(("127.0.0.1", 8765), m.Handler).serve_forever()
