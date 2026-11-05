"""Lists the frames of an animated WebP: rectangle, duration, blend/dispose, chunk types.
usage: Scripts/webp_frames.py file.webp ..."""
import struct, sys, collections
def parse(path):
    b=open(path,'rb').read(); assert b[:4]==b'RIFF' and b[8:12]==b'WEBP'
    i=12; frames=[]; info={}
    while i<len(b):
        t=b[i:i+4]; n=struct.unpack('<I',b[i+4:i+8])[0]; d=b[i+8:i+8+n]
        if t==b'ANIM': info['loop']=struct.unpack('<H',d[4:6])[0]
        if t==b'ANMF':
            x=int.from_bytes(d[0:3],'little')*2; y=int.from_bytes(d[3:6],'little')*2
            w=int.from_bytes(d[6:9],'little')+1; h=int.from_bytes(d[9:12],'little')+1
            dur=int.from_bytes(d[12:15],'little'); fl=d[15]
            j=16; subs=[]
            while j<len(d):
                st=d[j:j+4]; sn=struct.unpack('<I',d[j+4:j+8])[0]; subs.append((st.decode(),sn)); j+=8+sn+(sn&1)
            frames.append(dict(rect=(x,y,w,h),dur=dur,blend=not(fl&2),dispose=bool(fl&1),subs=subs,size=n))
        i+=8+n+(n&1)
    return info,frames
if __name__ == "__main__":
  for p in sys.argv[1:]:
    info,fr=parse(p)
    full=[f for f in fr if f['rect'][2]>=470 and f['rect'][3]>=470]
    kinds=collections.Counter('+'.join(s for s,_ in f['subs']) for f in fr)
    area=sum(f['rect'][2]*f['rect'][3] for f in fr)/len(fr)
    print(p, 'frames',len(fr),'durs',collections.Counter(f['dur'] for f in fr).most_common(2),
          'fullframes',len(full),'avg area %.0f'%area,'blend',sum(f['blend'] for f in fr),
          'dispose',sum(f['dispose'] for f in fr),kinds,'avgKB %.1f'%(sum(f['size'] for f in fr)/len(fr)/1024))
