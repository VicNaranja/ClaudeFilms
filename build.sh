#!/bin/bash
# Compila ClaudeFilms y genera ClaudeFilms.app en esta carpeta.
# Uso: ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

APP="ClaudeFilms.app"
BUILD="build"
mkdir -p "$BUILD"

FLAGS=(-O -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0")

# Apaño para Command Line Tools con archivos de dos versiones mezclados
# (error "redefinition of module 'SwiftBridging'"). Oculta el module.modulemap
# duplicado solo durante la compilación, sin tocar nada del sistema.
CLT_SWIFT_INC="/Library/Developer/CommandLineTools/usr/include/swift"
if [ -f "$CLT_SWIFT_INC/module.modulemap" ] && [ -f "$CLT_SWIFT_INC/bridging.modulemap" ]; then
    : > "$BUILD/empty.modulemap"
    cat > "$BUILD/overlay.yaml" <<EOF
{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "directory", "name": "$CLT_SWIFT_INC",
  "contents": [ { "type": "file", "name": "module.modulemap", "external-contents": "$PWD/$BUILD/empty.modulemap" } ] } ] }
EOF
    FLAGS+=(-vfsoverlay "$BUILD/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$BUILD/overlay.yaml")
fi

# Motor de VLC (reproductor integrado). Se descarga con ./scripts/get_vlckit.sh
VLCKIT="Vendor/VLCKit.framework"
if [ ! -d "$VLCKIT" ]; then
    echo "Falta VLCKit. Ejecuta primero: ./scripts/get_vlckit.sh"; exit 1
fi
FLAGS+=(-F Vendor -framework VLCKit -Xlinker -rpath -Xlinker @executable_path/../Frameworks)

echo "▸ Compilando…"
SOURCES=()
while IFS= read -r f; do SOURCES+=("$f"); done < <(find Sources -name '*.swift' | sort)
swiftc "${FLAGS[@]}" "${SOURCES[@]}" -o "$BUILD/ClaudeFilms"

echo "▸ Creando ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/ClaudeFilms" "$APP/Contents/MacOS/ClaudeFilms"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
if [ -d Resources/Fondos ]; then cp -R Resources/Fondos "$APP/Contents/Resources/"; fi
mkdir -p "$APP/Contents/Frameworks"
ditto "$VLCKIT" "$APP/Contents/Frameworks/VLCKit.framework"

# Firma. Con la firma «ad hoc» (-) macOS olvida los permisos (Accesibilidad…) en cada compilación;
# con un certificado propio y siempre el mismo, los conserva. Si existe el certificado
# «ClaudeFilms Local» en el llavero se usa; si no, firma ad hoc como antes.
IDENTITY="ClaudeFilms Local"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    codesign --force --sign "$IDENTITY" "$APP" >/dev/null 2>&1 || echo "  (aviso: no se pudo firmar con «$IDENTITY»)"
else
    echo "  (aviso: sin certificado «$IDENTITY»: firma ad hoc; macOS pedirá otra vez los permisos)"
    codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "  (aviso: no se pudo firmar la app)"
fi
echo "✓ Listo: $PWD/$APP"
