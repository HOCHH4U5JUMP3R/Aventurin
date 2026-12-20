#!/usr/bin/env bash
# Regenerates every Aventurin icon asset from Scripts/app-icon/icons.py.
# Needs python3, node with playwright (Chromium), and ImageMagick (`convert`).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$(mktemp -d)"
python3 "$REPO/Scripts/app-icon/icons.py" "$OUT"
node "$REPO/Scripts/app-icon/render.js" "$OUT"
A="$REPO/Aventurin/Assets.xcassets"
B="$A/App Icon & Top Shelf Image.brandassets"
for L in Back Middle Front; do
  l=$(echo "$L" | tr 'A-Z' 'a-z')
  cp "$OUT/tv_small@1x_$l.png" "$B/App Icon.imagestack/$L.imagestacklayer/Content.imageset/icon@1x.png"
  cp "$OUT/tv_small@2x_$l.png" "$B/App Icon.imagestack/$L.imagestacklayer/Content.imageset/icon@2x.png"
  cp "$OUT/tv_store_$l.png" "$B/App Icon - App Store.imagestack/$L.imagestacklayer/Content.imageset/icon.png"
done
cp "$OUT"/topshelf@1x.png "$OUT"/topshelf@2x.png "$B/Top Shelf Image.imageset/"
cp "$OUT"/topshelf-wide@1x.png "$OUT"/topshelf-wide@2x.png "$B/Top Shelf Image Wide.imageset/"
# tvOS wants the back layer and the Top Shelf images opaque.
for f in "$B"/*/Back.imagestacklayer/Content.imageset/*.png "$B"/Top*/*.png; do
  convert "$f" -background "#0E3B2C" -alpha remove -alpha off "$f"
done
cp "$OUT"/logo.png "$OUT"/logo@2x.png "$A/Logo.imageset/"
for n in PremiumLogo_Hero PremiumLogo_Medium PremiumLogo_Small PremiumBadge; do
  cp "$OUT/$n.png" "$OUT/$n@2x.png" "$OUT/$n@3x.png" "$A/$n.imageset/"
done
cp "$OUT/icon_gem.png" "$REPO/Aventurin/Platforms/iOS/AppIcon.icon/Assets/gem.png"
cp "$OUT/icon_sparkles.png" "$REPO/Aventurin/Platforms/iOS/AppIcon.icon/Assets/sparkles.png"
cp "$OUT/full_1024.png" "$REPO/.github/aventurin-logo.png"
rm -rf "$OUT"
