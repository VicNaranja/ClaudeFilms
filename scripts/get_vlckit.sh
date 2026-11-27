#!/bin/bash
# Descarga VLCKit 3.7.3 (motor de VLC) desde VideoLAN, comprueba su huella y deja
# el framework en Vendor/VLCKit.framework. Uso: ./scripts/get_vlckit.sh
set -euo pipefail
cd "$(dirname "$0")/.."

URL="https://download.videolan.org/pub/cocoapods/prod/VLCKit-3.7.3-319ed2c0-79128878.tar.xz"
SHA256="019afdae4e2e2d0f3ac325fac8f7ba0af25dca70b9d157df7d60db88e0be8e5d"   # la del podspec oficial

if [ -d Vendor/VLCKit.framework ]; then echo "Ya está: Vendor/VLCKit.framework"; exit 0; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo "▸ Descargando VLCKit (88 MB)…"
curl -fSL -o "$TMP/vlckit.tar.xz" "$URL"
echo "$SHA256  $TMP/vlckit.tar.xz" | shasum -a 256 -c -
tar -xf "$TMP/vlckit.tar.xz" -C "$TMP"
mkdir -p Vendor
ditto "$TMP/VLCKit - binary package/VLCKit.xcframework/macos-arm64_x86_64/VLCKit.framework" Vendor/VLCKit.framework
cp "$TMP/VLCKit - binary package/COPYING.txt" Vendor/VLCKit-LICENCIA.txt
echo "✓ Listo: Vendor/VLCKit.framework"
