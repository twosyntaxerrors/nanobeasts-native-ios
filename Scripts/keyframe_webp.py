"""Re-encode an animated WebP so every frame is a full-canvas, no-blend keyframe.
SDWebImage can then decode any frame on its own instead of re-blending from frame 0.
usage: Scripts/keyframe_webp.py in.webp out.webp [quality=80] [alpha_quality=100] [method=6]
Used for the expanded-roster idle-v2 loops (Design Assets/Expanded Roster/R2 Delivery/idle-v2)."""
import io, struct, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from PIL import Image, ImageSequence

def chunk(tag, data):
    return tag + struct.pack('<I', len(data)) + data + (b'\0' if len(data) & 1 else b'')

def still_payload(frame, q, aq, m):
    buf = io.BytesIO()
    frame.save(buf, 'WEBP', quality=q, alpha_quality=aq, method=m, exact=False)
    b = buf.getvalue(); i = 12; out = b''
    while i < len(b):
        tag = b[i:i+4]; n = struct.unpack('<I', b[i+4:i+8])[0]
        if tag in (b'ALPH', b'VP8 ', b'VP8L'):
            out += chunk(tag, b[i+8:i+8+n])
        i += 8 + n + (n & 1)
    return out

def main(src, dst, q=80, aq=100, m=6):
    im = Image.open(src); w, h = im.size
    loop = im.info.get('loop', 0); body = b''
    from webp_frames import parse
    durations = [f['dur'] for f in parse(src)[1]]  # Pillow reports each frame's duration one frame late
    for f, dur in zip(ImageSequence.Iterator(im), durations):
        rgba = f.convert('RGBA')
        hdr = (0).to_bytes(3, 'little') * 2 + (w-1).to_bytes(3, 'little') + (h-1).to_bytes(3, 'little')
        hdr += int(dur).to_bytes(3, 'little') + bytes([0b10])  # no-blend, no-dispose
        body += chunk(b'ANMF', hdr + still_payload(rgba, q, aq, m))
    vp8x = bytes([0b00010010, 0, 0, 0]) + (w-1).to_bytes(3, 'little') + (h-1).to_bytes(3, 'little')  # alpha + anim
    anim = struct.pack('<IH', 0, loop)
    payload = b'WEBP' + chunk(b'VP8X', vp8x) + chunk(b'ANIM', anim) + body
    open(dst, 'wb').write(b'RIFF' + struct.pack('<I', len(payload)) + payload)

if __name__ == '__main__':
    a = sys.argv[1:]
    main(a[0], a[1], *(int(x) for x in a[2:]))
