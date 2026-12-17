"""For each Home v3 transition, the scales that make the clip's first frame match
the old form's Home idle size (startScale) and its last frame match the new
form's (endScale)."""
import json
from pathlib import Path
from PIL import Image
ROOT = Path(__file__).resolve().parents[1]
D = ROOT / "Design Assets/R2 Delivery/home-v3"
MAN = ROOT / "Nanobeasts/Resources/home-v3-manifest.json"

def height(path, frame=0):
    im = Image.open(path); im.seek(frame if frame >= 0 else im.n_frames - 1)
    a = im.convert("RGBA").getchannel("A").point(lambda v: 255 if v > 40 else 0)
    box = a.getbbox()
    return (box[3] - box[1]) / im.height if box else None

m = json.loads(MAN.read_text())
for key, t in m["transitions"].items():
    before = key.rsplit("-", 2)[0] if key.endswith("-evo") else key[:-len("-hatch")]
    src = m["eggs" if key.endswith("-hatch") else "creatures"].get(before)
    clip = D / "transition" / f"{key}.webp"
    if not src or not clip.exists():
        print("skip", key); continue
    idle = D / Path(src["idle"]).relative_to("images/home-v3")
    hc, hi = height(clip), height(idle) if idle.exists() else None
    if not hc or not hi:
        print("skip", key); continue
    scale = round((hi * src["size"]) / (hc * t["size"]), 3)
    t["startScale"] = scale
    after = m["creatures"].get(key.split("-")[1] if key.endswith("-evo") else before)
    if after:
        ha = height(D / Path(after["idle"]).relative_to("images/home-v3"))
        t["endScale"] = round((ha * after["size"]) / (height(clip, -1) * t["size"]), 3)
    print(key, scale, t.get("endScale"))
MAN.write_text(json.dumps(m, indent=2) + "\n")
