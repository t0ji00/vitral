#!/bin/bash
# Compila en release y deja la app en .build/<NOMBRE>.app, con firma ad hoc. No instala ni borra nada.
# Está en una carpeta oculta para que macOS no la ofrezca en «Abrir con» junto a la instalada.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
# El nombre visible se define solo en el archivo NOMBRE. Identificador y esquema de enlaces son internos y no cambian.
NOMBRE="$(cat NOMBRE)"
APP=".build/$NOMBRE.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/es.lproj"
cp -f "$BIN/MiArchivos" "$APP/Contents/MacOS/$NOMBRE"
sed "s/@NOMBRE@/$NOMBRE/g" Info.plist > "$APP/Contents/Info.plist"
printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n"Abrir en %s" = "Abrir en %s";\n' "$NOMBRE" "$NOMBRE" "$NOMBRE" "$NOMBRE" > "$APP/Contents/Resources/es.lproj/InfoPlist.strings"
"$BIN/Pruebas" --icono "$APP/Contents/Resources/Icono.icns"
codesign --force --options runtime --entitlements Permisos.plist -s - "$APP"
echo "Lista: $(pwd)/$APP"
./olvidar-copia.sh
