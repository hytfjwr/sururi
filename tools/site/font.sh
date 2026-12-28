#!/bin/sh
# font.sh <ZenMaruGothic-Bold.ttf>: cuts the typeface of the headings down to the characters of the headings and
# writes site/fonts. Needed again when a heading gets a new character, which tools/site/test.mjs notices. Needs uv.
# The file comes from https://github.com/googlefonts/zen-marugothic
set -eu
font="$1"
cd "$(dirname "$0")/../.."
codes=$(node tools/site/headings.mjs)
uv run --no-project --with fonttools==4.60.1 --with brotli==1.1.0 pyftsubset "$font" --unicodes="$codes" \
    --flavor=woff2 --layout-features='palt,kern' --no-hinting --desubroutinize --output-file=site/fonts/zen-maru-gothic.woff2
cat > site/fonts/zen-maru-gothic.css <<CSS
/* Zen Maru Gothic Bold, only the characters of the headings. SIL Open Font License 1.1, see licenses/. */
@font-face {
  font-family: "Zen Maru Gothic Sururi";
  src: url("zen-maru-gothic.woff2") format("woff2");
  font-weight: 700;
  font-display: optional;
  unicode-range: $codes;
}
CSS
