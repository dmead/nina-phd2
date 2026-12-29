# contactsheet.ps1 -Dir <folder of FITS subs> -Out sheet.png [-Title 'M 31, 12 March'] [-Verdict @{ 'file.fits' = 'DELETE: cloud' }]
# Contact sheet of a night's NINA subs: one stretched thumbnail per FITS, captioned with
# time, filter, HFR, stars and a verdict from NINA's image history.
# Stretch is shared per filter (from that filter's first frame) so trees, twilight and
# cloud show up as brightness/background changes between frames of the same filter.
# Reads uncompressed 16-bit FITS only (not XISF, TIFF or .fz).
param(
  [Parameter(Mandatory)][string]$Dir,          # folder of FITS subs
  [Parameter(Mandatory)][string]$Out,          # output PNG
  [string]$Title = '',
  [int]$Thumb = 300,                           # thumbnail edge in px
  [int]$Cols = 5,
  [hashtable]$Verdict = @{}                    # filename -> 'OK'|'CHECK'|'DELETE: reason'
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
Add-Type -AssemblyName System.Drawing
if (-not ('ContactFits' -as [type])) {
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Text.RegularExpressions;
public static class ContactFits {
  // Returns binned (mean) image as float[], plus w,h. Handles BITPIX 16 with BZERO.
  public static float[] Load(string path, int target, out int ow, out int oh, out string hdr) {
    byte[] b = File.ReadAllBytes(path); int off = 0; var sb = new StringBuilder();
    while (true) { string blk = Encoding.ASCII.GetString(b, off, 2880); sb.Append(blk); off += 2880;
      bool end = false; for (int i = 0; i < 36; i++) if (blk.Substring(i*80, 8).TrimEnd() == "END") end = true; if (end) break; }
    hdr = sb.ToString();
    if (!Regex.IsMatch(hdr, @"BITPIX\s*=\s*16\b") || !Regex.IsMatch(hdr, @"NAXIS\s*=\s*2\b")) throw new Exception("not an uncompressed 16-bit mono FITS: " + path);
    int w = int.Parse(Regex.Match(hdr, @"NAXIS1\s*=\s*(\d+)").Groups[1].Value);
    int h = int.Parse(Regex.Match(hdr, @"NAXIS2\s*=\s*(\d+)").Groups[1].Value);
    var bz = Regex.Match(hdr, @"BZERO\s*=\s*([-\d.E+]+)"); double bzero = bz.Success ? double.Parse(bz.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture) : 0;
    int bin = Math.Max(1, (int)Math.Ceiling(Math.Max(w, h) / (double)target));
    ow = w / bin; oh = h / bin; var v = new float[ow * oh];
    for (int y = 0; y < oh; y++) for (int x = 0; x < ow; x++) {
      double s = 0;
      for (int dy = 0; dy < bin; dy++) { int row = (y*bin + dy) * w; for (int dx = 0; dx < bin; dx++) {
        int o = off + 2 * (row + x*bin + dx); short raw = (short)((b[o] << 8) | b[o+1]); s += raw + bzero; } }
      v[y*ow + x] = (float)(s / (bin*bin)); }
    return v;
  }
  // STF-style: shadows = median - 2.8*MAD, midtone chosen so median maps to 0.25.
  public static double[] Stf(float[] v) {
    var s = (float[])v.Clone(); Array.Sort(s); double med = s[s.Length/2];
    var d = new float[s.Length]; for (int i = 0; i < s.Length; i++) d[i] = Math.Abs(s[i] - (float)med); Array.Sort(d);
    double mad = Math.Max(1, d[d.Length/2] * 1.4826);
    double lo = med - 2.8 * mad, hi = s[(int)(s.Length * 0.9995)]; if (hi <= med) hi = med + 10*mad;
    double m = (med - lo) / (hi - lo); double t = 0.25; // MTF(m)=t  -> solve midtone balance
    double mb = m * (t - 1) / (2*t*m - t - m);
    return new double[] { lo, hi, mb, med };
  }
  public static System.Drawing.Bitmap Render(float[] v, int w, int h, double[] p) {
    var bmp = new System.Drawing.Bitmap(w, h);
    double lo = p[0], hi = p[1], mb = p[2];
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
      double t = (v[y*w+x] - lo) / (hi - lo); t = Math.Max(0, Math.Min(1, t));
      double r = (t == 0) ? 0 : (t == 1 ? 1 : ((mb - 1) * t) / ((2*mb - 1) * t - mb));
      int g = (int)Math.Round(255 * Math.Max(0, Math.Min(1, r)));
      bmp.SetPixel(x, y, System.Drawing.Color.FromArgb(g, g, g)); }
    return bmp;
  }
}
'@
}

$files = Get-ChildItem $Dir -Filter *.fits | Sort-Object Name
if (-not $files) { throw "no FITS in $Dir" }
# NINA image history for HFR / stars, matched by exposure start time in the filename.
$hist = @()
try { $hist = @(Get-Nina 'image-history?all=true') } catch {}

$stretch = @{}; $tiles = @()
foreach ($f in $files) {
  $w = 0; $h = 0; $hdr = ''
  $v = [ContactFits]::Load($f.FullName, $Thumb, [ref]$w, [ref]$h, [ref]$hdr)
  $filt = ([regex]::Match($hdr, "FILTER\s*=\s*'([^']*)'").Groups[1].Value).Trim()
  $exp = [regex]::Match($hdr, 'EXPTIME\s*=\s*([\d.]+)').Groups[1].Value
  $ccdt = [regex]::Match($hdr, 'CCD-TEMP\s*=\s*([-\d.]+)').Groups[1].Value
  $alt = [regex]::Match($hdr, 'CENTALT\s*=\s*([-\d.]+)').Groups[1].Value
  $dobs = [regex]::Match($hdr, "DATE-LOC\s*=\s*'([^']*)'").Groups[1].Value
  $start = if ($dobs) { [datetime]$dobs } else { $f.LastWriteTime }
  if (-not $stretch.ContainsKey($filt)) { $stretch[$filt] = [ContactFits]::Stf($v) }
  $own = [ContactFits]::Stf($v)
  $useOwn = $own[3] -gt $stretch[$filt][1]   # brighter than the shared stretch can show: use its own
  $bmp = [ContactFits]::Render($v, $w, $h, $(if ($useOwn) { $own } else { $stretch[$filt] }))
  # history entry matched by file name
  $he = $hist | Where-Object { $_.Filename -eq $f.Name } | Select-Object -Last 1
  $tiles += [pscustomobject]@{ File = $f.Name; Bmp = $bmp; Filter = $filt; Exp = [double]$exp; Start = $start
    Temp = $ccdt; Alt = $alt; Hfr = $he.HFR; Stars = $he.Stars; Rms = $(if ($he.RmsText -match '\(([\d.]+)"\)') { $matches[1] } else { '' }); MedAdu = [int]$own[3]; OwnStretch = $useOwn
    Verdict = $(if ($Verdict.ContainsKey($f.Name)) { $Verdict[$f.Name] } else { 'OK' }) }
  "{0}  {1,-8} med={2,6} hfr={3:N2} stars={4} alt={5} -> {6}" -f $start.ToString('HH:mm'), $filt, [int]$own[3], [double]$he.HFR, $he.Stars, $alt, $tiles[-1].Verdict
}

$pad = 8; $cap = 54; $tw = $Thumb; $th = $Thumb
$rows = [math]::Ceiling($tiles.Count / $Cols); $head = if ($Title) { 44 } else { 0 }
$W = $Cols * ($tw + $pad) + $pad; $H = $head + $rows * ($th + $cap + $pad) + $pad + 22
$sheet = New-Object Drawing.Bitmap $W, $H
$g = [Drawing.Graphics]::FromImage($sheet); $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'ClearTypeGridFit'
$g.Clear([Drawing.Color]::FromArgb(24, 24, 28))
$fT = New-Object Drawing.Font 'Segoe UI', 15, ([Drawing.FontStyle]::Bold)
$f1 = New-Object Drawing.Font 'Segoe UI', 9.5, ([Drawing.FontStyle]::Bold)
$f2 = New-Object Drawing.Font 'Segoe UI', 8.5
$white = [Drawing.Brushes]::White; $grey = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(185, 185, 195))
$col = @{ OK = [Drawing.Color]::FromArgb(70, 160, 90); CHECK = [Drawing.Color]::FromArgb(220, 160, 40); DELETE = [Drawing.Color]::FromArgb(210, 60, 60) }
if ($Title) { $g.DrawString($Title, $fT, $white, $pad, 10) }
for ($i = 0; $i -lt $tiles.Count; $i++) {
  $t = $tiles[$i]; $cx = $pad + ($i % $Cols) * ($tw + $pad); $cy = $head + $pad + [math]::Floor($i / $Cols) * ($th + $cap + $pad)
  $g.DrawImage($t.Bmp, $cx + [int](($tw - $t.Bmp.Width)/2), $cy, $t.Bmp.Width, $t.Bmp.Height)
  $kind = ($t.Verdict -split ':')[0].Trim(); $c = $col[$kind]; if (-not $c) { $c = $col.OK }
  $pen = New-Object Drawing.Pen $c, 4; $g.DrawRectangle($pen, $cx, $cy, $tw - 1, $th - 1)
  $line1 = '{0}  {1} {2}s{3}' -f $t.Start.ToString('HH:mm'), $t.Filter, $t.Exp, $(if ($t.Rms -and [double]$t.Rms -gt 0) { "  guide $($t.Rms)""" } elseif ($t.Rms) { '  unguided' } else { '' })
  $hfr = if ($t.Hfr) { 'HFR {0:N2}' -f [double]$t.Hfr } else { 'HFR -' }
  $line2 = ('{0}  {1} stars  alt {2:N0}' + [char]0x00B0 + '  bg {3}') -f $hfr, $(if ($null -ne $t.Stars) { $t.Stars } else { '-' }), [double]$t.Alt, $t.MedAdu
  $g.DrawString($line1, $f1, $white, $cx, $cy + $th + 3)
  $g.DrawString($line2, $f2, $grey, $cx, $cy + $th + 20)
  $note = if ($t.MedAdu -ge 60000) { '  [SATURATED]' } elseif ($t.OwnStretch) { '  [own stretch]' } else { '' }
  $g.DrawString($t.Verdict + $note, $f2, (New-Object Drawing.SolidBrush $c), $cx, $cy + $th + 35)
}
$g.DrawString('Stretch shared per filter (from its first frame). Frames too bright for it use their own stretch. Border: green keep, amber check, red delete.', $f2, $grey, $pad, $H - 20)
$g.Dispose()
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out); New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
$sheet.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
"saved $Out ${W}x$H"

