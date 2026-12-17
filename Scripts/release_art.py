"""Package v1.1 named resources for R2. Each pack contains only data."""
import json, hashlib, plistlib, subprocess, sys, shutil
from pathlib import Path
root=Path('Nanobeasts/Resources')
out=Path('build/r211')
out.mkdir(parents=True, exist_ok=True)
for name in ['Retro','PlayHard','LaunchGlitchletStride.imageset']:
    files=[p for p in (Path('Design Assets/R2 Delivery/update11')/name).rglob('*') if p.is_file() and p.name!='Contents.json']
    pack={p.parent.stem:p.read_bytes() for p in files}
    assert len(pack)==len(files)>0
    if name=='Retro':
        for f in (root/'Fonts').glob('*.ttf'):
            if f.name.startswith(('Jersey','Tiny','Nunito')): pack[f.name]=f.read_bytes()
    if name=='PlayHard':
        for f in root.glob('*hard-poster.jpg'): pack[f.name]=f.read_bytes()
    (out/(name.split('.')[0]+'.plist')).write_bytes(plistlib.dumps(pack,fmt=plistlib.FMT_BINARY))
    print(name,len(pack))
reels = root / 'LabReels'
clips = {f.name:f.read_bytes() for f in reels.iterdir() if f.suffix in ('.png','.webp')}
assert len(clips) == 6
(out/'LabReels.plist').write_bytes(plistlib.dumps(clips, fmt=plistlib.FMT_BINARY))
for video in [*root.glob('*hard-poster.jpg'), *root.glob('*hard-preview.mp4'), reels/'how-it-works.mp4']:
    shutil.copyfile(video, out/video.name)
shutil.copyfile('videos/nanobeasts-whats-new/renders/whats-new-share.mp4',out/'whats-new.mp4')
inventory = {}
for f in sorted(out.iterdir()):
    if f.suffix not in ('.mp4', '.plist', '.jpg'): continue
    data = f.read_bytes()
    inventory[f.name] = dict(bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
    if f.suffix == '.plist':
        inventory[f.name]['assets'] = sorted(plistlib.loads(data))
        assert inventory[f.name]['sha256'] in Path('Nanobeasts/Services/UpdateArt.swift').read_text(), f
Path('AppStoreReview/R2-1.1.json').write_text(json.dumps(inventory, indent=2)+'\n')
if '--publish' in sys.argv:
    for f in sorted(out.iterdir()):
        if f.suffix not in ('.mp4', '.plist', '.jpg'): continue
        key='updates/1-1/'+f.name
        digest=hashlib.sha256(f.read_bytes()).hexdigest()
        url='https://assets.nanobeasts.app/'+key
        def live():
            headers=subprocess.run(['curl','-fsSI',url],capture_output=True,text=True).stdout.lower()
            return 'etag: "'+hashlib.md5(f.read_bytes()).hexdigest()+'"' in headers
        if not live():
            subprocess.run([str(Path.home()/'.npm-global/bin/wrangler'),'r2','object','put','nanobeasts-assets/'+key,'--remote','--file',str(f),'--content-type','video/mp4' if f.suffix=='.mp4' else 'image/jpeg' if f.suffix=='.jpg' else 'application/octet-stream'],check=True)
            assert live(),key
        print('verified',key,digest,flush=True)
