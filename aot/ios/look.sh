#!/bin/bash
# Load the first world at one spot with given graphics settings; report speed and how black the view through the arch is.
#   PHONE=<udid> APP_ID=<id> look.sh name High|Low ["sg.EffectsQuality=0 r.VolumetricFog=0 ..."]
# sg.* and gus.Name=value go to GameUserSettings.ini, the rest to Engine.ini (the game overrides some of those: smoothing is gus.AntiAliasingType). Starts from the copies in build/pg-dl/cfg. Results: build/pg-dl/look/
set -u; cd "$(dirname "$0")/../.."; N=$1 LV=$2 SET="${3:-}"; C=build/pg-dl/cfg; O=build/pg-dl/look; mkdir -p $O
W=Documents/prefix/drive_c/users/mobile/AppData/Local/Pal/Saved/Config/Windows
lim(){ perl -e 'alarm shift; exec @ARGV' "$@"; }
python3 - "$C" "$LV" "$SET" "$O/$N" <<'P'
import sys,re
c,lv,st,o=sys.argv[1:]; hi=lv=='High'
g=open(c+('/GameUserSettings.orig' if hi else '/GUS.new'),newline='').read(); e=open(c+('/Engine.orig' if hi else '/Engine.new'),newline='').read()
nl='\r\n' if '\r\n' in e else '\n'; r=[]
for s in st.split():
    k,v=s.split('=')
    if k.startswith('sg.'):
        g,n=re.subn(r'(?m)^'+re.escape(k)+r'=\d+','%s=%s'%(k,v),g); assert n==1,k
    elif k.startswith('gus.'):      # any other line of GameUserSettings.ini
        g,n=re.subn(r'(?m)^'+re.escape(k[4:])+r'=[^\r\n]*',lambda m:k[4:]+'='+v,g); assert n>=1,k
    else: r.append(s)
if r:
    if '[SystemSettings]' in e: e=e.replace('[SystemSettings]',nl.join(['[SystemSettings]']+r))
    else: e=e.rstrip()+nl+nl+nl.join(['[SystemSettings]']+r)+nl
open(o+'.gus','w',newline='').write(g); open(o+'.eng','w',newline='').write(e)
P
[ $? = 0 ] || exit 1
lim 30 xcrun devicectl device process launch --terminate-existing --device $PHONE $APP_ID trim >/dev/null 2>&1; sleep 2
for x in gus:GameUserSettings.ini eng:Engine.ini; do f=${x#*:}
  lim 20 ios-deploy --id $PHONE --no-wifi --bundle_id $APP_ID --upload $O/$N.${x%%:*} --to $W/$f >/dev/null 2>&1
  T=$(mktemp -d); lim 20 ios-deploy --id $PHONE --no-wifi --bundle_id $APP_ID --download=/$W/$f --to $T >/dev/null 2>&1
  cmp -s $O/$N.${x%%:*} $T/$W/$f || { echo "$N: $f did not arrive"; exit 1; }
done
lim 170 bash build/pg-dl/go.sh noinstall > $O/$N.play 2>&1 || { echo "$N: did not reach the world: $(tail -1 $O/$N.play)"; exit 1; }
# the world counts as showing once the green health bar is there and the middle is no longer dark (it fades in); then let it settle and fill the speed average
for i in $(seq 1 24); do sleep 3; bash aot/ios/tap.sh - - $O/$N.w.png
  python3 -c "
import sys; from PIL import Image, ImageStat
p=Image.open('$O/$N.w.png').convert('RGB'); h=sum(1 for q in p.crop((30,835,240,900)).getdata() if q[1]>150 and q[0]<130 and q[2]<150); i=p.convert('L').crop((300,350,1000,800)); sys.exit(0 if h>150 and ImageStat.Stat(i).mean[0]>25 else 1)" 2>/dev/null && ok=1 && break; done
[ "${ok:-}" ] || { echo "$N: the world never showed"; exit 1; }
sleep 20; bash build/pg-dl/follow.sh 1 0 > /dev/null 2>&1; cp build/pg-dl/nowc.png $O/$N.png; cp build/pg-dl/u/Documents/wine-log.txt $O/$N.log
python3 - $O/$N "$SET" "$LV" <<'P'
import sys,re
from PIL import Image
o,s,lv=sys.argv[1:]; i=Image.open(o+'.png').convert('L').crop((750,130,836,420)); p=list(i.tobytes())
g=[float(x) for x in re.findall(rb'PRESENT_GAP\] #\d+ gap_avg=([\d.]+)ms',open(o+'.log','rb').read())][-3:]
print('%s: %s %s | arch black %d%% | %.1f fps'%(o.split('/')[-1],lv,s or '(as is)',100*sum(v<10 for v in p)/len(p),1000*len(g)/sum(g)))
P
