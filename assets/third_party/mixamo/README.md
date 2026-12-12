`rifle_run.res`: Mixamo "Rifle Run" (Adobe), mapped onto the rifleman skeleton with `tools/retarget_mixamo.gd`.
Free to use in the game, but not CC0: do not redistribute it or the raw FBX as a standalone asset.

Commercial packaging audit (2026-12-11):

- Adobe's official FAQ permits royalty-free use of Mixamo characters and animations
  in commercial video games: https://helpx.adobe.com/creative-cloud/faq/mixamo-faq.html
- `world/infantry_crowd.gd` preloads `rifle_run.res` and uses its `run_rifle` clip
  as an integrated animation. This runtime resource may ship inside the compiled
  game package; it remains Adobe/Mixamo content, not CC0.
- Do not ship or publicly commit the raw Mixamo FBX, or distribute `rifle_run.res`
  separately as an animation asset. Conversion/retargeting does not remove its
  source restrictions. Keep raw authoring downloads outside the release payload.
- The local record does not preserve the Adobe account/download date or original
  download hash. Retain those acquisition details privately when available.
- No mandatory credit is identified in the cited FAQ; this is a game-use record,
  not permission to publish an animation library or source asset download.
