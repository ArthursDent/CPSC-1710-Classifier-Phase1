# Unity Labs VFX flipbooks

- Publisher: Unity Labs Paris.
- Page: https://unity.com/blog/engine-platform/free-vfx-image-sequences-flipbooks
- Retrieved: 2026-12-08. Cost: $0.
- License: CC0 1.0. The page says: "Here are some image sequences we want to share with you under CC0 license. Feel free to use them in your projects!"
- Each zip's `.tga` sheet (1024x1024, 5x5 frames, RGBA) converted to PNG with no other change:
- `explosion_5x5.png` `5342092F75F42136A64771F280D60CE3D6A2A3BA1ED1E4D0DFDDD35F82ACD4F9`
  - from https://unity3d.com/files/labs/downloads/vfx/assets01/Explosion01-light/Explosion01-light-flipbooks.zip (zip SHA-256 `BCE903F3CA2C5DB078FE8ABBC80B2D5A67C52E87A8BCF3B185C921A019FF1480`)
- `smoke_5x5.png` `AED2C3BDFCF2F73064D0567E60B4963D776C0656DFD8464BF0B5F6D3BA94CF13`
  - from https://unity3d.com/files/labs/downloads/vfx/assets01/Explosion01-light-nofire/Explosion01-light-nofire-flipbooks.zip (zip SHA-256 `04007BD02EE96B86EB898A08B99AE0BC70B225E5737060B6D68552CD340DDEE6`)
- Used by `world/flipbook.gdshader` for impact dust, smoke and explosions. Render-only.
