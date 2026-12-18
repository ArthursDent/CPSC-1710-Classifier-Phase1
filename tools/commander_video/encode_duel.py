"""Encode captured duel video (.avi from Godot --write-movie or frame_*.jpg folder) to web-ready H.264 MP4 via Blender FFmpeg.

Usage:
  blender --background --python tools/commander_video/encode_duel.py -- <input_avi_or_frames_dir> <out_mp4> [fps]
"""
from pathlib import Path
import sys
import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if len(argv) < 2:
    raise SystemExit("Usage: encode_duel.py -- <input_avi_or_frames_dir> <out_mp4> [fps]")

src = Path(argv[0]).resolve()
out_mp4 = Path(argv[1]).resolve()
fps = int(argv[2]) if len(argv) >= 3 else 30

out_mp4.parent.mkdir(parents=True, exist_ok=True)
scene = bpy.context.scene
scene.render.resolution_x = 1280
scene.render.resolution_y = 720
scene.render.resolution_percentage = 100
scene.render.fps = fps
editor = scene.sequence_editor_create()

if src.is_file():
    strip = editor.strips.new_movie("Duel", str(src), 1, 1)
    frame_count = int(strip.frame_final_duration)
else:
    files = sorted(src.glob("frame_*.jpg"))
    if not files:
        raise SystemExit(f"No frame_*.jpg files found in {src}")
    strip = editor.strips.new_image("Duel", str(files[0]), 1, 1)
    for f in files[1:]:
        strip.elements.append(f.name)
    frame_count = len(files)

scene.frame_start = 1
scene.frame_end = frame_count
scene.render.image_settings.media_type = "VIDEO"
scene.render.ffmpeg.format = "MPEG4"
scene.render.ffmpeg.codec = "H264"
scene.render.ffmpeg.constant_rate_factor = "LOW"
scene.render.ffmpeg.ffmpeg_preset = "GOOD"
scene.render.filepath = str(out_mp4)
scene.view_settings.view_transform = "Standard"
scene.render.use_sequencer = True

bpy.ops.render.render(animation=True)
assert out_mp4.exists() and out_mp4.stat().st_size > 10000, f"MP4 missing or too small: {out_mp4}"
print(f"Encoded {frame_count} frames @ {fps} fps -> {out_mp4} ({out_mp4.stat().st_size / 1e6:.2f} MB)")
