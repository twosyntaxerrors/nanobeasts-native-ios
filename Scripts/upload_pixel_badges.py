"""Upload the versioned pixel set to Nanobeasts R2 and validate the public bytes."""
import hashlib, json, subprocess, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
folder = Path(__file__).resolve().parents[1] / "Design Assets/R2 Delivery/pixel-badges"
entries = json.loads((folder / "upload-manifest.json").read_text())
assert len(entries) == len(set(e['key'] for e in entries)) == 64
def verify(e, probe=False):
    try:
        request = urllib.request.Request('https://assets.nanobeasts.app/'+e['key']+('?probe=1' if probe else '?v=1'),headers={'User-Agent':'nanobeasts-asset-check'})
        with urllib.request.urlopen(request,timeout=15) as response:
            return response.headers.get_content_type()=='image/webp' and hashlib.sha256(response.read()).hexdigest()==e['sha256']
    except OSError:
        return False
def upload(e):
    path=folder/e['file']
    assert path.parent==folder and e['key']=='images/badges/pixel-v1/'+path.name
    assert hashlib.sha256(path.read_bytes()).hexdigest()==e['sha256']
    if '--check' in sys.argv: return verify(e)
    if '--resume' in sys.argv and verify(e, probe=True): return True
    result = subprocess.run([str(Path.home()/'.npm-global/bin/wrangler'),'r2','object','put','nanobeasts-assets/'+e['key'],'--file',str(path),'--remote','--content-type','image/webp','--cache-control','public, max-age=31536000, immutable'],capture_output=True,text=True)
    if result.returncode:
        print(e['file'],(result.stderr or result.stdout)[-500:],flush=True)
        return False
    for delay in (0,2,6):
        time.sleep(delay)
        if verify(e): return True
    return False
with ThreadPoolExecutor(3) as pool:
    results={}
    for e,ok in zip(entries,pool.map(upload,entries)):
        results[e['file']]=ok
        print(len(results),e['file'],ok,flush=True)
if len(results)==64:
    (folder/'verified.json').write_text(json.dumps(results,indent=2)+'\n')
sys.exit(not all(results.values()))
