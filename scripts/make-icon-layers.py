#!/usr/bin/env python3
"""Draws the app icon's layers as 1024x1024 SVGs: ring.svg (refresh ring with arrowhead) and
hands.svg (clock hands at 10:10).

Usage: scripts/make-icon-layers.py ClockSetter/AppIcon.icon

The background gradient, glass and shadow settings live in ClockSetter/AppIcon.icon/icon.json,
which also opens in Icon Composer (Xcode > Open Developer Tool > Icon Composer).
Preview without Xcode:
  "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" \
    ClockSetter/AppIcon.icon --export-image --output-file preview.png --platform iOS \
    --rendition Default --width 1024 --height 1024 --scale 1 --design-generation 27
"""
import math, sys, os
out = sys.argv[1]
os.makedirs(os.path.join(out, "Assets"), exist_ok=True)
C = 512.0

def pt(clock_deg, r):
    """Point at a clock angle (0 = 12 o'clock, clockwise), SVG coordinates (y down)."""
    a = math.radians(clock_deg)
    return (C + r * math.sin(a), C - r * math.cos(a))

def f(p): return f"{p[0]:.2f} {p[1]:.2f}"

# Ring: an arc from just right of 12 o'clock all the way round, ending in an arrowhead that
# points clockwise into the gap at the top ("time moves on / set again").
R, W = 318.0, 62.0
start, end = 24.0, 318.0                     # clock degrees; gap at the top
s, e = pt(start, R), pt(end, R)
large = 1 if (end - start) > 180 else 0
ring_path = f'M {f(s)} A {R} {R} 0 {large} 1 {f(e)}'
# Arrowhead: base across the ring at `end`, tip ahead along the clockwise tangent.
a = math.radians(end)
tangent = (math.cos(a), math.sin(a))          # clockwise direction in SVG coordinates
normal = (math.sin(a), -math.cos(a))          # outward
half, length = 78.0, 92.0
base = pt(end, R)
tip = (base[0] + tangent[0] * length, base[1] + tangent[1] * length)
outer = (base[0] + normal[0] * half, base[1] + normal[1] * half)
inner = (base[0] - normal[0] * half, base[1] - normal[1] * half)
arrow = f'M {f(tip)} L {f(outer)} L {f(inner)} Z'

ring = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <path d="{ring_path}" fill="none" stroke="#FFFFFF" stroke-width="{W}" stroke-linecap="round"/>
  <path d="{arrow}" fill="#FFFFFF" stroke="#FFFFFF" stroke-width="14" stroke-linejoin="round"/>
</svg>
'''

# Hands at 10:10 and a centre dot.
hour, minute = pt(305, 150), pt(60, 205)
hands = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <path d="M {C} {C} L {f(hour)}" fill="none" stroke="#FFFFFF" stroke-width="52" stroke-linecap="round"/>
  <path d="M {C} {C} L {f(minute)}" fill="none" stroke="#FFFFFF" stroke-width="40" stroke-linecap="round"/>
  <circle cx="{C}" cy="{C}" r="40" fill="#FFFFFF"/>
</svg>
'''
open(os.path.join(out, "Assets", "ring.svg"), "w").write(ring)
open(os.path.join(out, "Assets", "hands.svg"), "w").write(hands)
print("ok")
