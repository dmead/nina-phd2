"""Writes a made-up PHD2 guide log with one known fault, to check that guidereport.ps1 names it: make_guide_log.py KIND FILE"""
import random, sys

kind, path = sys.argv[1:3]
random.seed(7)
# size of the error in pixels (2 arcsec each) and its lag-1 correlation, for RA and Dec
ra, ac, de, dac = dict(good=(.25, 0, .25, 0), drift=(.8, .9, .3, 0), over=(.8, -.5, .5, 0), chase=(.7, 0, .4, 0), seeing=(.6, .1, .6, 0),
                       jump=(.25, 0, .25, 0), lost=(.25, 0, .25, 0), polar=(.25, 0, .7, .9))[kind]
out = ["Guiding Begins at 2026-01-01 00:00:00", "Pixel scale = 2.00 arc-sec/px, Binning = 1, Focal length = 300 mm", "Exposure = 2000 ms",
       "X guide algorithm = Hysteresis, Hysteresis = 0.100, Aggression = 0.700, Minimum move = 0.200",
       "Frame,Time,mount,dx,dy,RARawDistance,DECRawDistance,RAGuideDistance,DECGuideDistance,RADuration,RADirection,DECDuration,DECDirection,XStep,YStep,StarMass,SNR,ErrorCode"]
x = y = 0.0
for i in range(1, 1600):
    t = i * 2.2
    x = ac * x + random.gauss(0, ra * (1 - ac * ac) ** .5); y = dac * y + random.gauss(0, de * (1 - dac * dac) ** .5)
    if kind == "lost" and i % 4 == 0:
        out.append('%d,%.3f,"DROP",,,,,,,,,,,,,0,0.00,4,"Star lost - low SNR"' % (i, t)); continue
    j = 6.0 if kind == "jump" and i in (800, 801) else 0
    pulse = 120 if kind in ("chase", "seeing") and abs(x) > (.1 if kind == "chase" else .8) else 0
    dd = "S" if kind == "polar" or y > 0 else "N"
    out.append('%d,%.3f,"Mount",0,0,%.3f,%.3f,0,0,%d,%s,%d,%s,,,20000,50.00,0' % (i, t, x + j, y, pulse, ("E" if x > 0 else "W") if pulse else "", 60 if abs(y) > .4 else 0, dd if abs(y) > .4 else ""))
out.append("Guiding Ends at 2026-01-01 00:58:40")
open(path, "w").write("\n".join(out) + "\n")
