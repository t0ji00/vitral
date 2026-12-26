#!/bin/bash
# Firma la app ya compilada con un certificado del llavero, comprueba la firma, la copia a /Applications y la abre.
# Con el mismo certificado en todas las versiones, macOS conserva los permisos al actualizar. Los ajustes no se tocan.
# macOS pide la contraseña del llavero al firmar: tiene que haber una persona delante. No compila.
#
#   ./build.sh && ./instalar.sh
#
# Con otro certificado: FIRMA="Mi certificado" ./instalar.sh
# Sin certificado, solo firma ad hoc (macOS volverá a pedir los permisos en cada versión): ADHOC=1 ./instalar.sh
# Para probar el script sin instalar: ADHOC=1 DESTINO=/otra/carpeta NOABRIR=1 ./instalar.sh
set -euo pipefail
cd "$(dirname "$0")"

NOMBRE="$(cat NOMBRE)"; ORIGEN="$PWD/.build/$NOMBRE.app"; ID=es.miarchivos.app; FIRMA="${FIRMA:-Mi certificado}"
DESTINO="${DESTINO:-/Applications}"; FINAL="$DESTINO/$NOMBRE.app"
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
mal() { echo "Error: $*" >&2; exit 1; }
id_de() { /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$1/Contents/Info.plist" 2>/dev/null || true; }

# Todo lo que puede fallar se mira antes de pedir la contraseña.
[ -d "$ORIGEN" ] || mal "no hay app compilada. Ejecuta antes ./build.sh."
codesign --verify --strict "$ORIGEN" || mal "la app compilada está dañada. Ejecuta antes ./build.sh."
[ "$(id_de "$ORIGEN")" = "$ID" ] || mal "la app compilada no es $NOMBRE."
[ -d "$DESTINO" ] && [ -w "$DESTINO" ] || mal "no puedo escribir en $DESTINO."
if [ -e "$FINAL" ] || [ -L "$FINAL" ]; then [ "$(id_de "$FINAL")" = "$ID" ] || mal "en $FINAL hay otra app. No la toco."; fi

PASO="$(mktemp -d "${TMPDIR:-/tmp}/vitral-instalar.XXXXXX")"; NUEVA="$DESTINO/.$NOMBRE-nueva-$$.app"
trap 'rm -rf "$PASO" "$NUEVA"' EXIT
APP="$PASO/$NOMBRE.app"; ditto "$ORIGEN" "$APP"

if [ -n "${ADHOC:-}" ]; then
  codesign --force --options runtime --entitlements Permisos.plist -s - "$APP"
else
  KC="$HOME/Library/Keychains/login.keychain-db"
  HASH="$(security find-certificate -c "$FIRMA" -Z "$KC" 2>/dev/null | awk '/SHA-1/{print $NF; exit}' || true)"
  [ -n "$HASH" ] || mal "no encuentro «$FIRMA» en el llavero de inicio de sesión. No se ha instalado nada. Sin certificado, usa ADHOC=1."
  echo "Firmando con «$FIRMA»: macOS pedirá confirmación. Escribe tu contraseña y pulsa «Permitir» (no «Permitir siempre»)…"
  codesign --force --options runtime --entitlements Permisos.plist --keychain "$KC" -s "$HASH" "$APP" || mal "la firma se canceló o falló. No se ha instalado nada."
fi

comprobar() {
  codesign --verify --strict "$1" || mal "la firma no es válida."
  local d e; d="$(codesign -dvv "$1" 2>&1)"; e="$(codesign -d --entitlements - --xml "$1" 2>/dev/null | plutil -convert json -o - -)"
  [ -n "${ADHOC:-}" ] || grep -qxF "Authority=$FIRMA" <<< "$d" || mal "la firma no es de «$FIRMA»."
  grep -qx "Identifier=$ID" <<< "$d" || mal "el identificador no es $ID."
  grep -qE "flags=.*runtime" <<< "$d" || mal "falta el hardened runtime."
  # Solo pedirle cosas a Finder, nada más.
  [ "$(tr -d '{} \n' <<< "$e")" = '"com.apple.security.automation.apple-events":true' ] || mal "los permisos de la firma no son los esperados: $e"
}
comprobar "$APP"
ditto "$APP" "$NUEVA"; comprobar "$NUEVA"

# Si está abierta se le pide que se cierre, como con ⌘Q: guarda sus pestañas y, si hay una operación en curso, pregunta. Nunca se fuerza.
abiertas() {
  osascript -l JavaScript - "$FINAL" "$1" <<'JS'
ObjC.import('AppKit')
function run(a) {
  const x = $.NSWorkspace.sharedWorkspace.runningApplications.js.filter(p => !p.bundleURL.isNil() && p.bundleURL.path.js === a[0])
  if (a[1] === 'cerrar') x.forEach(p => p.terminate)
  return x.length
}
JS
}
if [ "$(abiertas mirar)" != 0 ]; then
  echo "Cerrando la versión abierta…"; abiertas cerrar > /dev/null
  for _ in $(seq "${ESPERA:-60}"); do [ "$(abiertas mirar)" = 0 ] && break; sleep 1; done
  [ "$(abiertas mirar)" = 0 ] || mal "$NOMBRE sigue abierta: puede que tenga una operación en curso. No se ha cambiado nada; ciérrala y vuelve a ejecutar este script."
fi

# La versión anterior no se borra: se aparta en una carpeta oculta y se da de baja, para que «Abrir con» no muestre dos.
if [ -e "$FINAL" ]; then
  A="$PWD/.anteriores"; mkdir -p "$A"; V="$A/$NOMBRE $(date '+%Y-%m-%d %H.%M.%S').app"
  mv -n "$FINAL" "$V"; [ ! -e "$FINAL" ] || mal "no he podido apartar la versión anterior."
  "$LS" -u "$V" 2>/dev/null || true
  echo "Versión anterior apartada en: $V"
fi
mv -n "$NUEVA" "$FINAL"; [ ! -e "$NUEVA" ] || mal "no he podido dejar la app en $FINAL."
comprobar "$FINAL"
[ "$DESTINO" = /Applications ] && "$LS" -f "$FINAL"
echo "Instalada: $FINAL"
[ -n "${NOABRIR:-}" ] || open "$FINAL"
