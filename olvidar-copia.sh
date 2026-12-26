#!/bin/bash
# macOS registra la copia de desarrollo cada vez que se ejecuta, y «Abrir con» mostraría dos. Esto deja solo la de /Applications.
cd "$(dirname "$0")"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/.build/$(cat NOMBRE).app" 2>/dev/null
exit 0
