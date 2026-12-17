"""Render silent, full-screen iPhone tooltip captures from the isolated Debug profile."""
from pathlib import Path
import subprocess
import sys

frames = Path(sys.argv[1])
out = Path("build/r211")
out.mkdir(parents=True, exist_ok=True)
# Hold every tip long enough to read it, with extra time for the longer pages.
timeline = out.parent / "tutorial.ffconcat"
lines = ["ffconcat version 1.0"]
for page, duration in enumerate([6, 5, 5, 5, 6, 5, 7, 6, 5]):
    for frame in range(8):
        source = frames.resolve() / f"page-{page}-{frame}.jpg"
        assert source.is_file() and "'" not in str(source)
        lines += [f"file '{source}'", f"duration {0.16 if frame < 7 else duration - 1.12}"]
lines.append(f"file '{source}'")
timeline.write_text("\n".join(lines) + "\n")
subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0",
                "-i", str(timeline), "-an", "-vf", "fps=25,scale=720:1558:flags=lanczos,setsar=1",
                "-c:v", "libx264", "-crf", "17", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
                str(out / "tutorial-play.mp4")], check=True)
