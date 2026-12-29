"""A stand-in for NINA's Advanced API (HTTP) and PHD2's event server (TCP), for testing the scripts without a telescope.

  python fake_rig.py HTTP_PORT PHD_PORT [name=value ...]

GET /ctl?name=value changes the state while it runs; GET /log lists every command received, in order. Standard library only.
"""
import datetime, json, socketserver, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, urlparse

T0 = time.time()
S = dict(cam=True, mount=True, temp=-10.0, cooler=True, power=40, ramp=0, target=-10.0, expEnd=0, bin=1, pier="pierWest", tracking=True,
         mode="Sidereal", slewEnd=0, slews=0, parked=False, parkFails=0, ra=10.0, dec=12.0, alt=55.0, filt="L", cover="Open", coverStuck=False,
         phd="Guiding", hfr=2.0, stars=800, rms=0.5, offTarget=False, afBin=False, calFails=False, recool=False, warmIgnored=False,
         noStart=False, guideExp=2000, star=True, hasCooler=True, count=2)
LOG, HIST, LOCK = [], [], threading.RLock()
AF = {"n": 0, "due": 0}
FILTERS = [{"Name": n, "Id": i} for i, n in enumerate(["L", "R", "G", "B", "Ha"])]


def conv(v):
    if v.lower() in ("true", "false"): return v.lower() == "true"
    try: return int(v)
    except ValueError: pass
    try: return float(v)
    except ValueError: return v


def add_sub(exp=300, filt=None):
    HIST.append(dict(ExposureTime=exp, ImageType="LIGHT", Filter=filt or S["filt"], RmsText='0.25 (%.2f")' % S["rms"], HFR=S["hfr"], Stars=S["stars"],
                     Median=1900, TargetName="T", Filename="sub%04d.fits" % (len(HIST) + 1),
                     Date=(datetime.datetime.now() + datetime.timedelta(milliseconds=len(HIST))).isoformat()))


def tick():
    """Advance temperature, exposure and autofocus to the present."""
    now = time.time()
    if S["ramp"]:
        step = 60 * (now - S.get("last", now))
        d = S["target"] - S["temp"]
        S["temp"] += max(-step, min(step, d))
        if abs(d) <= step and S["ramp"] == "warm":
            S.update(ramp=0, cooler=False, power=0)
            if S["recool"]: S.update(ramp="cold", target=-20.0, power=100, recool=False)
    S["last"] = now
    if S["expEnd"] and now > S["expEnd"]: S["expEnd"] = 0; add_sub(S["expLen"])
    if AF["due"] and now > AF["due"]:
        AF.update(n=AF["n"] + 1, due=0)
        if S["afBin"]: S["bin"] = 2


def mount():
    sl = time.time() < S["slewEnd"]
    return dict(Connected=S["mount"], Name="Fake mount", RightAscension=S["ra"], Declination=S["dec"], RightAscensionString="ra", DeclinationString="dec", Altitude=S["alt"], Azimuth=120.0,
                SideOfPier=S["pier"], TrackingEnabled=S["tracking"], TrackingMode=S["mode"], AtPark=S["parked"], Slewing=sl, TimeToMeridianFlipString="01:00:00")


def camera():
    ex = time.time() < S["expEnd"]
    return dict(Connected=S["cam"], Name="Fake camera", CameraState="Exposing" if ex else "Idle", IsExposing=ex, ExposureEndTime="x", Temperature=S["temp"], TemperatureSetPoint=S["target"],
                CanSetTemperature=S["hasCooler"], CoolerOn=S["cooler"], CoolerPower=S["power"], BinX=S["bin"], BinY=S["bin"])


def api(path, q):
    p = path
    if p == "version": return "2.2.15.4"
    if p == "equipment/camera/info": return camera()
    if p == "equipment/mount/info": return mount()
    wheel = dict(Connected=True, IsMoving=False, Name="Fake wheel", SelectedFilter=dict(Name=S["filt"]), AvailableFilters=FILTERS)
    flat = dict(Connected=True, Name="Fake cover", CoverState=S["cover"], SupportsOpenClose=True, LightOn=False)
    if p == "equipment/filterwheel/info": return wheel
    if p == "equipment/flatdevice/info": return flat
    if p == "equipment/info": return dict(Camera=camera(), Mount=mount(), FilterWheel=wheel, FlatDevice=flat, Focuser=dict(Connected=True, Name="Fake focuser"), Guider=dict(Connected=True, Name="PHD2"))
    if p == "profile/show": return dict(TelescopeSettings=dict(FocalLength=800), CameraSettings=dict(PixelSize=3.76), ImageFileSettings=dict(FilePath="C:\\nowhere"), FilterWheelSettings=dict(FilterWheelFilters=FILTERS), MeridianFlipSettings=dict(MinutesAfterMeridian=5, PauseTimeBeforeMeridian=0))
    if p == "image-history": return len(HIST) if q.get("count") == "true" else list(HIST)
    if p == "equipment/focuser/last-af": return dict(Timestamp="af%d" % AF["n"], CalculatedFocusPoint=dict(Position=5000, Value=1.9))
    LOG.append("nina " + path + ("?" + "&".join("%s=%s" % i for i in q.items()) if q else ""))
    if p == "equipment/mount/slew":
        S.update(slewEnd=time.time() + 3)
        if not S["offTarget"]: S.update(ra=float(q["ra"]) / 15 + 0.01, dec=float(q["dec"]) + 0.05)
        return "Slew started"
    if p == "equipment/mount/park":
        S["slewEnd"] = time.time() + 2
        if S["parkFails"]: S["parkFails"] -= 1
        else: S.update(parked=True, tracking=False)
        return "Parking"
    if p == "equipment/mount/tracking": S["tracking"] = q["mode"] != "4"; return "Tracking mode changed"
    if p == "equipment/filterwheel/change-filter": S["filt"] = FILTERS[int(q["filterId"])]["Name"]; return "Filter changed"
    if p == "equipment/focuser/auto-focus": AF["due"] = time.time() + 2; return "Autofocus started"
    if p == "equipment/camera/set-binning": S["bin"] = int(q["binning"][0]); return "Binning set"
    if p == "equipment/camera/capture":
        if S["noStart"]: raise ValueError("Camera busy")
        S.update(expLen=float(q["duration"]), expEnd=time.time() + float(q["duration"])); return "Capture started"
    if p == "equipment/camera/warm":
        if q.get("cancel"): S["ramp"] = 0; return "Cancelled"
        if not S["warmIgnored"]: S.update(ramp="warm", target=15.0, power=10)
        return "Warming started"
    if p == "equipment/camera/cool": S.update(ramp="cool", target=float(q["temperature"]), cooler=True, power=20, warmIgnored=False); return "Cooling started"
    if p == "equipment/flatdevice/set-cover":
        if not S["coverStuck"]: S["cover"] = "Closed" if q["closed"] == "true" else "Open"
        return "Cover moving"
    if p == "sequence/stop": S["expEnd"] = 0; return "Sequence stopped"
    raise ValueError("Unknown endpoint " + p)


class Http(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_GET(self):
        u = urlparse(self.path); q = dict(parse_qsl(u.query)); code = 200
        with LOCK:
            tick()
            if u.path == "/ctl":
                for k, v in q.items():
                    if k == "sub": add_sub()
                    else: S[k] = conv(v)
                r = "ok"
            elif u.path == "/log": r = LOG
            else:
                try: r = dict(Response=api(u.path.replace("/v2/api/", "", 1), q), Error="", StatusCode=200, Success=True, Type="API")
                except Exception as e: code = 409; r = dict(Response="", Error=str(e), StatusCode=409, Success=False, Type="API")
        b = json.dumps(r).encode()
        self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)


class Phd(socketserver.StreamRequestHandler):
    def send(self, o):
        with self.wl: self.wfile.write((json.dumps(o, separators=(",", ":")) + "\r\n").encode()); self.wfile.flush()

    def events(self):
        f = 0
        try:
            while True:
                time.sleep(0.3); f += 1; st = S["phd"]
                if st == "Guiding" and S["star"]: self.send(dict(Event="GuideStep", Frame=f, RADistanceRaw=0.1, DECDistanceRaw=-0.1, SNR=50, StarMass=9000))
                elif st == "LostLock" or (st == "Guiding" and not S["star"]): self.send(dict(Event="StarLost", Frame=f, Status="Star lost - low SNR"))
                elif st == "Looping": self.send(dict(Event="LoopingExposures", Frame=f))
        except OSError: pass

    def later(self, sec, state=None, event=None):
        def go():
            if state: S["phd"] = state
            if event:
                try: self.send(event)
                except OSError: pass
        t = threading.Timer(sec, go); t.daemon = True; t.start()

    def handle(self):
        self.wl = threading.Lock()
        for e in (dict(Event="Version", PHDVersion="fake"), dict(Event="CalibrationComplete", Mount="old"), dict(Event="AppState", State=S["phd"])): self.send(e)
        threading.Thread(target=self.events, daemon=True).start()
        for raw in self.rfile:
            r = json.loads(raw); m = r["method"]; p = r.get("params"); res = 0; err = None
            if m == "get_app_state": res = S["phd"]
            elif m == "get_exposure": res = S["guideExp"]
            elif m == "get_pixel_scale": res = 3.2
            elif m == "get_profile": res = dict(id=1, name="Fake")
            elif m == "get_algo_param_names": res = ["algorithmName", "minMove", "aggression"]
            elif m == "get_algo_param": res = 0.7
            elif m == "get_calibration_data": res = dict(calibrated=True, xRate=5.0)
            else:
                LOG.append("phd " + m + (" " + json.dumps(p) if p is not None else ""))
                if m == "stop_capture": S["phd"] = "Stopped"
                elif m == "dither" and S["phd"] != "Guiding": err = "cannot dither when not guiding"
                elif m == "guide":
                    if p.get("recalibrate"):
                        S["phd"] = "Calibrating"; self.later(0.5, event=dict(Event="StartCalibration", Mount="Fake"))
                        if S["calFails"]: self.later(1.5, "Stopped", dict(Event="CalibrationFailed", Reason="RA calibration failed: star did not move enough"))
                        else: self.later(1.5, event=dict(Event="CalibrationComplete", Mount="Fake")); self.later(2, "Guiding"); self.later(2.5, event=dict(Event="SettleDone", Status=0))
                    else: self.later(1, "Guiding"); self.later(2, event=dict(Event="SettleDone", Status=0))
                elif m not in ("set_paused", "set_exposure", "set_algo_param", "loop"): err = "method not found"
            self.send(dict(jsonrpc="2.0", id=r["id"], error=dict(code=1, message=err)) if err else dict(jsonrpc="2.0", id=r["id"], result=res))


class Tcp(socketserver.ThreadingTCPServer):
    daemon_threads = True; allow_reuse_address = False


if __name__ == "__main__":
    for a in sys.argv[3:]: k, v = a.split("=", 1); S[k] = conv(v)
    if S.pop("exposing", False): S.update(expLen=9999, expEnd=time.time() + 9999)
    for _ in range(S["count"]): add_sub()
    threading.Thread(target=Tcp(("127.0.0.1", int(sys.argv[2])), Phd).serve_forever, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Http).serve_forever()
