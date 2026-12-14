# Preservation increment — December 13

111 files / 296.9 MiB not in the sealed archive: the corrected E2 results (`*-eval-20261213`,
`e2-frozen-primary*`, `experiment2-paper-figures*`), changed review screenshots and
`datasets/experiment1-prediction-v13/structured-data.tar.gz` (the LFS file).
Local: `outputs/preservation-increment-20261213/` (`increment.tar.gz`, `manifest.json` with per-file SHA-256).
Drive: `preservation-increment-20261213/` inside the private archive folder (same parent as the sealed archive).
Verified: every tar member re-hashed against the manifest; `rclone check` 0 differences on both uploaded files
(tarball SHA-256 `211ef9cd…c774919`). Restore by extracting the tarball to a new directory.
The sealed archive is untouched. The increment excludes `data/matches/test-*`, `outputs/regression` and `outputs/snapshots` (regenerated/negligible).
No source files were removed.
