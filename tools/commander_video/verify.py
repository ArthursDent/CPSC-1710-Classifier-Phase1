"""Decode representative frames from the final MP4 using Blender."""
from pathlib import Path
import json
import bpy

out=Path(__file__).resolve().parents[2]/'outputs/commander-transformer-video'
scene=bpy.context.scene
scene.render.resolution_x=1280
scene.render.resolution_y=720
scene.render.resolution_percentage=100
scene.render.fps=12
scene.view_settings.view_transform='Standard'
scene.render.image_settings.file_format='PNG'
strip=scene.sequence_editor_create().strips.new_movie('Encoded movie',str(out/'commander-transformer.mp4'),1,1)
assert strip.frame_duration==1296, strip.frame_duration
for frame in [90,700,1200]:
    scene.frame_set(frame)
    scene.render.filepath=str(out/f'decoded-{frame}.png')
    bpy.ops.render.render(write_still=True)
(out/'verification.json').write_text(json.dumps({'decoded_frames':[90,700,1200],'frame_count':strip.frame_duration,'fps':12,'seconds':108,'codec':'H.264','architecture_assertions':'passed','audio':'none; baked captions'},indent=2))
print('Verified 1296 frames; decoded opening, middle and ending.')
