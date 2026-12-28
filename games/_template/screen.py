#!/usr/bin/env python3
"""This game's screens, told apart by a few points of a phone screenshot. Needs Pillow.
  screen.py what picture.png      prints a name for the screen                 (aot/ios/play.sh)
  screen.py inworld picture.png   exit 0 when the game is ready to be measured  (aot/ios/look.sh)
Write both for your game: take pictures with "aot/ios/tap.sh - - picture.png", find a point or a
box that only one screen has (a button's colour, a bright title), and test it here. Keep the names
simple (letters only): play.sh looks up TAP_<name> in test.env. games/palworld/screen.py is a
worked example. Screenshots of a game never go into the repository."""
import sys
from PIL import Image

def what(path):
    i = Image.open(path).convert('RGB')
    return 'other'          # nothing recognised: play.sh waits and looks again

def inworld(path):
    i = Image.open(path).convert('RGB')
    return False            # never ready: look.sh reports "the world never showed"

if __name__ == '__main__':
    if sys.argv[1] == 'what': print(what(sys.argv[2]))
    elif sys.argv[1] == 'inworld': sys.exit(0 if inworld(sys.argv[2]) else 1)
    else: sys.exit('usage: screen.py what|inworld picture.png')
