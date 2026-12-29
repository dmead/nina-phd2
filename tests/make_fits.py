"""Writes three small made-up FITS subs, to test contactsheet.ps1: make_fits.py FOLDER"""
import array, os, random, sys

random.seed(3); w = h = 400
for n in range(1, 4):
    a = array.array("h", (int(random.gauss(900 + 200 * n, 30)) - 32768 for _ in range(w * h)))
    for _ in range(60):
        p = random.randrange(5, h - 5) * w + random.randrange(5, w - 5)
        for d in (0, 1, w, w + 1): a[p + d] = 20000
    a.byteswap()
    cards = ["SIMPLE  =                    T", "BITPIX  =                   16", "NAXIS   =                    2", "NAXIS1  = %20d" % w, "NAXIS2  = %20d" % h, "BZERO   =                32768",
             "FILTER  = 'L       '", "EXPTIME =                300.0", "CENTALT =                 51.5", "DATE-LOC= '2026-01-01T01:%02d:00'" % (5 * n), "END"]
    head = "".join(c.ljust(80) for c in cards).ljust(2880).encode()
    b = a.tobytes()
    with open(os.path.join(sys.argv[1], "sub%04d.fits" % n), "wb") as f: f.write(head + b + bytes(-len(b) % 2880))
