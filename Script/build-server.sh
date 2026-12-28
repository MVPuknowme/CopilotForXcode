#!/bin/bash
# Xcode's ExtensionService phase produces resources consumed by both app targets.
set -euo pipefail
cd "$(dirname "$0")/../Server"
export PATH="$PATH:/usr/local/bin:/opt/homebrew/bin"
resources="${BUILT_PRODUCTS_DIR:?}/${CONTENTS_FOLDER_PATH:?}/Resources/webViewDist"

# The two pinned Darwin packages declare mutually exclusive CPUs. Ship both.
npm ci --force --include=dev --ignore-scripts --no-audit --no-fund
for arch in arm64 x64; do
    binary="node_modules/@github/copilot-language-server-darwin-$arch/copilot-language-server"
    if [[ ! -x "$binary" ]]; then
        echo "Missing executable $binary" >&2
        exit 1
    fi
    if [[ "$arch" == arm64 ]]; then
        cp "$binary" "$binary-arm64"
    fi
done

npm run build
mkdir -p "$resources"
cp -R dist/. "$resources/"
