#!/bin/bash
# Genera las capturas con la carpeta de pruebas. No muestra ventanas ni lee la pantalla.
cd "$(dirname "$0")"
mkdir -p capturas; D="$PWD/datos-prueba/disco"
for par in ${1:-iconos:iconos-oscuro lista:lista-claro dos-paneles:dos-paneles renombrar:renombrar-en-lote columnas:columnas ajustes-claro:ajustes renombrar-conflicto:renombrar-aviso buscar:buscar}; do
  .build/Vitral.app/Contents/MacOS/Vitral --pruebas "$D" --captura "${par%%:*}" "capturas/${par##*:}.png" &
done
wait
./olvidar-copia.sh
