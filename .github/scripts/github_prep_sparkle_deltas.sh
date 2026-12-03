#!/bin/bash
set -ex

pip3 install requests --break-system-packages
brew install --cask sparkle
sparkle_root=$(brew --caskroom sparkle)
for binary in "$sparkle_root"/*/bin/BinaryDelta; do
    if [[ -x "$binary" ]]; then
        xattr -cr "$binary"
        export PATH="$(dirname "$binary"):$PATH"
        break
    fi
done
command -v BinaryDelta

python3 ./devutils/generate_sparkle_deltas.py "$@"

echo 'deltas<<EOF' >> $GITHUB_OUTPUT
find ./release_asset/ -name '*.delta' >> $GITHUB_OUTPUT
echo EOF >> $GITHUB_OUTPUT
