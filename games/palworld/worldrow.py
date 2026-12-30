# rowpick.py picture [save-ref]: which row (0..3) of the world list is my test world? Compares each row's date text with build/save/testrow-<size>.txt.
# Prints the row, or nothing and exit 1 when no row or more than one row matches. "check N": also needs row N to be the lit one.
import os, sys, statistics
from PIL import Image
i = Image.open(sys.argv[1]).convert('L')
def bits(r):
    c = i.crop((245, 360 + 47 * r, 385, 379 + 47 * r)); p = list(c.tobytes()); m = statistics.median(p)
    return ''.join('1' if v > m + 55 else '0' for v in p)
R = 'build/save/testrow-%s.txt' % os.environ.get('PHONE', 'x')      # one per phone, one line per look of the row (lit or not); none: nothing is started
if len(sys.argv) > 3 and sys.argv[2] == 'save': open(R, 'a').write(bits(int(sys.argv[3])) + '\n'); sys.exit(0)
if not os.path.exists(R): sys.exit(1)
def lit(r): return statistics.median(list(i.crop((600, 350 + 47 * r, 900, 354 + 47 * r)).tobytes()))
if len(sys.argv) > 3 and sys.argv[2] == 'check':      # after the tap: row N is the lit one and no other is (a lit row's text reads differently, so no date check here)
    r = int(sys.argv[3]); sys.exit(0 if 50 <= lit(r) <= 62 and all(not 50 <= lit(k) <= 62 for k in range(3) if k != r) else 1)      # 56: the lit row; 35: a row; about 70: no row
refs = open(R).read().split(); hit = []
if refs == ['single']:      # a phone with only my test world: row 0 has a date, row 1 has none (a second world would have one: then nothing is started)
    if bits(0).count('1') > 100 and bits(1).count('1') == 0: print(0); sys.exit(0)
    sys.exit(1)
for r in range(4):
    b = bits(r); ink = b.count('1')
    if ink > 100 and any(sum(x != y for x, y in zip(b, ref)) < 0.015 * len(ref) for ref in refs): hit.append(r)
if len(hit) != 1: sys.exit(1)
print(hit[0])
