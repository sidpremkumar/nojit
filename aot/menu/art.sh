#!/bin/bash
# Palworld's official art from Steam's store files (Pocketpair's; for personal use, never in this repo). Goes to build/official/app.
set -eu; cd "$(dirname "$0")/../.."; O=build/official; mkdir -p $O/app; [ -z "${1:-}" ] && [ -f $O/app/Icon@3x.png ] && exit 0
B=https://cdn.cloudflare.steamstatic.com/steam/apps/1623730
for f in library_hero_2x.jpg logo_2x.png; do [ -f $O/$f ] || curl -sfL -m 60 -o $O/$f $B/$f; done
# the icon: the game's own, from its program file
G="local/madeira-data/Documents/wine/drive_c/Program Files (x86)/Steam/steamapps/common/Palworld/Palworld.exe"
python3 aot/menu/exeicon.py "$G" $O/exe-icon.png > /dev/null
python3 - $O <<'E'
import sys; from PIL import Image; o=sys.argv[1]
Image.open(o+'/library_hero_2x.jpg').convert('RGB').save(o+'/app/hero.jpg',quality=92)
l=Image.open(o+'/logo_2x.png').convert('RGBA'); l.crop(l.getchannel('A').getbbox()).save(o+'/app/logo.png')
c=Image.open(o+'/exe-icon.png').convert('RGBA'); i=Image.new('RGBA',c.size,c.getpixel((c.size[0]//2,6))); i.alpha_composite(c); m=c.size[0]//14; i=i.crop((m,m,c.size[0]-m,c.size[1]-m)).convert('RGB')      # round on a PC: its own purple fills the corners
for n,z in (('Icon@2x',120),('Icon@3x',180),('IconPad@2x',152)): i.resize((z,z),Image.LANCZOS).save(o+'/app/%s.png'%n)
i.resize((512,512)).save(o+'/icon-look.png')
E
