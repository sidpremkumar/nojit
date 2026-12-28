#!/usr/bin/env python3
"""base.py x y z heading_deg [houses_deep houses_wide floors] > plan.txt   A plan for build.py: a base (with an even houses_wide: a street straight ahead) in front of a character standing at x y z
(z is where the game really puts the character, not what the player file says: a character placed in the air falls)."""
import math, sys
x0, y0, z0, h = map(float, sys.argv[1:5]); D, W, F = (list(map(int, sys.argv[5:8])) + [2, 3, 3])[:3] if len(sys.argv) > 7 else (2, 3, 3)
P, H, S = 400, 325, 4; c, s = math.cos(math.radians(h)), math.sin(math.radians(h)); g = z0 - 90 + 25      # a cell, a storey, a house's side in cells
def put(n, a, r, u, turn=0): print('%s %.1f %.1f %.1f %.0f' % (n, x0 + a * c - r * s, y0 + a * s + r * c, g + u, h + turn))
wide, deep = W * (S + 1) + 1, 2 + D * (S + 1)
def cell(i, j): return 700 + P * i, (j - (wide - 1) / 2) * P
for i in range(deep):
    for j in range(wide): put(('Wooden_foundation', 'Stone_foundation')[(i + j) % 7 == 0], *cell(i, j), 0)
for d in range(D):
    for w in range(W):
        n = ('Wooden_wall', 'Stone_wall')[(d + w) % 2]; i0, j0 = 2 + d * (S + 1), 1 + w * (S + 1)
        for f in range(F):
            for k in range(S):
                a, r = cell(i0, j0 + k)
                if not (f == 0 and k == 1): put(n, a - P / 2, r, f * H, 0)          # the way in
                put(n, a - P / 2 + S * P, r, f * H, 180)
                a, r = cell(i0 + k, j0); put(n, a, r - P / 2, f * H, 90); put(n, a, r - P / 2 + S * P, f * H, 270)
                for m in range(S): put('Wooden_roof', *cell(i0 + k, j0 + m), (f + 1) * H)
for k in range(wide // 2):
  if abs(cell(0, 2 * k)[1]) > 300: put('TreasureBox_RequiredLongHold', *cell(0, 2 * k), 30, 180)
