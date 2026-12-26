#!/bin/bash
# Deja como estaba antes de Vitral: Finder abre las carpetas y «Mostrar en Finder» vuelve a Finder. Funciona aunque Vitral ya no exista.
A="/Applications/Vitral.app/Contents/MacOS/Vitral"
if [ -x "$A" ]; then "$A" --predeterminada no; else defaults delete -g NSFileViewer 2>/dev/null; echo "Vitral no está: macOS usa Finder. Reinicia las apps que tengas abiertas."; fi
