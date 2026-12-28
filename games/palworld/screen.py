#!/usr/bin/env python3
"""Palworld's screens, told apart by a few points of a phone screenshot (1320 pixels wide, phone held sideways).
  screen.py what picture.png      prints message, news, worlds, menu or other   (aot/ios/play.sh)
  screen.py inworld picture.png   exit 0 when the world is showing              (aot/ios/look.sh)"""
import sys
from PIL import Image, ImageStat

def what(path):
    i = Image.open(path).convert('RGB').crop((0, 180, 1320, 922))
    g = i.convert('L'); hi = lambda *b: g.crop(b).getextrema()[1]
    red = lambda x, y: (lambda p: p[0] > 90 and p[0] > 2 * p[1])(i.getpixel((x, y)))
    if hi(0, 10, 1320, 190) < 60 and hi(590, 465, 735, 500) > 120 and hi(400, 290, 920, 370) > 150: return 'message'
    elif red(1167, 68): return 'news'
    elif red(1105, 142) or red(1103, 126): return 'worlds'
    elif g.crop((360, 130, 960, 230)).resize((1, 1)).getpixel((0, 0)) > 150 and hi(0, 0, 1320, 742) - g.getextrema()[0] > 60: return 'menu'
    else: return 'other'

def inworld(path):
    # the world counts as showing once the green health bar is there and the middle is no longer dark (it fades in)
    p = Image.open(path).convert('RGB'); h = sum(1 for q in p.crop((30, 835, 240, 900)).getdata() if q[1] > 150 and q[0] < 130 and q[2] < 150)
    i = p.convert('L').crop((300, 350, 1000, 800)); return h > 150 and ImageStat.Stat(i).mean[0] > 25

if __name__ == '__main__':
    if sys.argv[1] == 'what': print(what(sys.argv[2]))
    elif sys.argv[1] == 'inworld': sys.exit(0 if inworld(sys.argv[2]) else 1)
    else: sys.exit('usage: screen.py what|inworld picture.png')
