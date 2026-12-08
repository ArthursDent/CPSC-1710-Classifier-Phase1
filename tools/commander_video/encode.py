"""Encode rendered PNG frames as H.264 MP4 using Blender's bundled FFmpeg."""
from pathlib import Path
import bpy

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'outputs/commander-transformer-video'
files=sorted((OUT/'frames').glob('*.png'))
assert len(files)==1296, f'Expected 1296 frames, got {len(files)}'
scene=bpy.context.scene
scene.render.resolution_x=1280
scene.render.resolution_y=720
scene.render.resolution_percentage=100
scene.render.fps=12
scene.frame_start=1
scene.frame_end=len(files)
editor=scene.sequence_editor_create()
strip=editor.strips.new_image('Commander transformer',str(files[0]),1,1)
for file in files[1:]: strip.elements.append(file.name)
scene.render.image_settings.media_type='VIDEO'
scene.render.ffmpeg.format='MPEG4'
scene.render.ffmpeg.codec='H264'
scene.render.ffmpeg.constant_rate_factor='HIGH'
scene.render.ffmpeg.ffmpeg_preset='GOOD'
scene.render.filepath=str(OUT/'commander-transformer.mp4')
scene.view_settings.view_transform='Standard'
scene.render.use_sequencer=True
bpy.ops.render.render(animation=True)
assert (OUT/'commander-transformer.mp4').stat().st_size>100000
print('MP4 encoded successfully.')
