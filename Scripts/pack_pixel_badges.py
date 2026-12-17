"""Split generated atlases with ffmpeg. Verify every nontransparent pixel after lossless encoding."""
from pathlib import Path
import subprocess, json, hashlib
from PIL import Image
import numpy as np

root = Path(__file__).resolve().parents[1]
sheets = root / 'Design Assets/Pixel Badges/Sheets'
out = root / 'Design Assets/R2 Delivery/pixel-badges'
out.mkdir(exist_ok=True, parents=True)
names = sorted(i.stem for i in (root/'Design/BadgeAssets/approved').glob('*.png'))
assert len(names) == 64
entries = []
for n, name in enumerate(names):
    src = sheets / (name + '.png' if name == 'streak-14' else f'{n//16}.png')
    pixels = np.asarray(Image.open(src).convert('RGBA'))
    height, width = pixels.shape[:2]
    x,y,w,h = 0,0,width,height
    if name != 'streak-14':
        def boundaries(alpha):
            result = [0]
            for i in range(1,4):
                mid = round(len(alpha)*i/4)
                result.append(min(range(mid-10, mid+11), key=lambda v:(alpha[v],abs(mid-v))))
            return result+[len(alpha)]
        col, row = n%4, n//4%4
        ys = boundaries((pixels[:,:,3]>64).sum(axis=1))
        y,h = ys[row],ys[row+1]-ys[row]
        xs = boundaries((pixels[y:y+h,:,3]>64).sum(axis=0))
        x,w = xs[col],xs[col+1]-xs[col]
    dst=out/(name+'.webp')
    subprocess.run(['ffmpeg','-loglevel','error','-y','-i',str(src),'-vf',f'format=bgra,crop={w}:{h}:{x}:{y}:exact=1','-c:v','libwebp','-lossless','1','-compression_level','6','-frames:v','1',str(dst)],check=True)
    expected = pixels[y:y+h,x:x+w]
    decoded = np.asarray(Image.open(dst).convert('RGBA'))
    assert np.array_equal(expected[:,:,3], decoded[:,:,3]), name
    visible = expected[:,:,3]>0
    assert np.array_equal(expected[visible],decoded[visible]),name
    assert not (decoded[[0,-1],:,3]>128).any() and not (decoded[:,[0,-1],3]>128).any(),name
    entries.append(dict(file=dst.name,key='images/badges/pixel-v1/'+dst.name,bytes=dst.stat().st_size,sha256=hashlib.sha256(dst.read_bytes()).hexdigest()))
(out/'upload-manifest.json').write_text(json.dumps(entries,indent=2)+'\n')
print(len(entries),sum(i['bytes'] for i in entries),'bytes verified')
