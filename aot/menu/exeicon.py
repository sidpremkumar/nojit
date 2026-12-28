# largest icon inside a Windows program -> png
import struct,sys,io
from PIL import Image
b=open(sys.argv[1],'rb').read(); pe=struct.unpack_from('<I',b,60)[0]; n,opt=struct.unpack_from('<H',b,pe+6)[0],struct.unpack_from('<H',b,pe+20)[0]; rs=struct.unpack_from('<I',b,pe+24+112+16)[0]
S=[struct.unpack_from('<4I',b,pe+24+opt+40*i+8) for i in range(n)]
def off(r): return next(r-va+raw for vs,va,rz,raw in S if va<=r<va+max(vs,rz))
base=off(rs)
def kids(o):
    a,c=struct.unpack_from('<2H',b,base+o+12); return [struct.unpack_from('<2I',b,base+o+16+8*i) for i in range(a+c)]
out=[]
for t,o in kids(0):
    if t!=3: continue
    for i,o2 in kids(o&0x7fffffff):
        for l,o3 in kids(o2&0x7fffffff):
            r,z=struct.unpack_from('<2I',b,base+o3); d=b[off(r):off(r)+z]
            if d[:4]==b'\x89PNG': im=Image.open(io.BytesIO(d))
            else:
                w,h=struct.unpack_from('<2i',d,4); im=Image.open(io.BytesIO(struct.pack('<3H4B2H2I',0,1,1,w&255,w&255,0,0,1,32,z,22)+d))
            out.append(im.convert('RGBA')); print(im.size)
max(out,key=lambda i:i.size[0]).save(sys.argv[2])
