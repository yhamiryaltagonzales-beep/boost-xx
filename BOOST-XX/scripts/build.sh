#!/bin/bash
# Compila BOOST XX y genera build/BOOST-XX.app y build/BOOST-XX.dmg
# Requiere SOLO para compilar: Xcode Command Line Tools (xcode-select --install). No hace falta para ejecutar la app.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v swiftc >/dev/null || { echo "✗ Falta swiftc. Instala las herramientas: xcode-select --install"; exit 1; }
rm -rf build; mkdir -p build/BOOST-XX.app/Contents/{MacOS,Resources}
APP=build/BOOST-XX.app
MAIN_SRC=$(find Sources/BoostXX Sources/Shared -name '*.swift')
HELP_SRC="Sources/Helper/main.swift Sources/Shared/SMC.swift"
ARCHS=""
for A in x86_64 arm64; do
  echo "▶ Compilando $A…"
  if swiftc -O -parse-as-library -target $A-apple-macos11.0 $MAIN_SRC -o build/BoostXX-$A \
     && swiftc -O -target $A-apple-macos11.0 $HELP_SRC -o build/helper-$A; then ARCHS="$ARCHS $A"
  else echo "  (omitido $A)"; fi
done
[ -n "$ARCHS" ] || { echo "✗ La compilación falló"; exit 1; }
lipo -create $(for A in $ARCHS; do echo build/BoostXX-$A; done) -output $APP/Contents/MacOS/BoostXX
lipo -create $(for A in $ARCHS; do echo build/helper-$A; done) -output $APP/Contents/MacOS/boostxx-helper
cp resources/Info.plist $APP/Contents/Info.plist
if [ -f resources/icon_1024.png ] && command -v iconutil >/dev/null; then
  IS=build/AppIcon.iconset; mkdir -p $IS
  for S in 16 32 128 256 512; do
    sips -z $S $S resources/icon_1024.png --out $IS/icon_${S}x${S}.png >/dev/null
    sips -z $((S*2)) $((S*2)) resources/icon_1024.png --out $IS/icon_${S}x${S}@2x.png >/dev/null
  done
  iconutil -c icns $IS -o $APP/Contents/Resources/AppIcon.icns
fi
codesign --force --deep --sign - $APP
echo "▶ Verificando…"
for f in Contents/MacOS/BoostXX Contents/MacOS/boostxx-helper Contents/Info.plist; do [ -e "$APP/$f" ] || { echo "✗ falta $f"; exit 1; }; done
codesign --verify --deep --strict $APP && echo "  firma OK"
# Pruebas rápidas del helper y del SMC
./$APP/Contents/MacOS/boostxx-helper status || echo "  (SMC no accesible en esta máquina)"
# DMG
STAGE=build/dmg; mkdir -p $STAGE; cp -R $APP $STAGE/; ln -s /Applications $STAGE/Applications
cp install.command $STAGE/install.command; cp README.txt $STAGE/README.txt
hdiutil create -volname "BOOST XX" -srcfolder $STAGE -ov -format UDZO build/BOOST-XX.dmg >/dev/null
rm -rf $STAGE build/BoostXX-* build/helper-* build/AppIcon.iconset
ls -la build; echo "✓ Listo: build/BOOST-XX.app y build/BOOST-XX.dmg"
