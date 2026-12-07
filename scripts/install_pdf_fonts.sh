#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assets/fonts
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
base="https://raw.githubusercontent.com/notofonts/noto-fonts/main"
for font in NotoSans-Regular.ttf NotoSans-Bold.ttf; do
  curl --fail --location --retry 3 "$base/hinted/ttf/NotoSans/$font" -o "$tmp/$font"
  test -s "$tmp/$font"
done
curl --fail --location --retry 3 "$base/LICENSE" -o "$tmp/OFL.txt"
test -s "$tmp/OFL.txt"
cp "$tmp/"* assets/fonts/
echo "PDF fonts installed. Commit both TTF files and OFL.txt before merging."
