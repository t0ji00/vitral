# Vitral

Administrador de archivos para macOS, nativo, en Swift (AppKit, con SwiftUI en hojas e información) y en español.

![Iconos con vista previa](capturas/previa/imagen.png)

*Todas las capturas usan archivos y apps inventados.*

## Funciones

- Vistas de iconos, lista y columnas, pestañas y dos paneles.
- Panel de vista previa (⇧⌘P): imágenes, PDF por páginas, texto y código, audio y vídeo. Vista Rápida con la barra espaciadora.
- Copiar (⌘C), cortar (⌘X) y pegar (⌘V), con progreso, cancelación, conflictos y deshacer (⌘Z).
- Renombrar en lote, comprimir y descomprimir, etiquetas, favoritos y búsqueda con Spotlight.
- Papelera: restaurar, eliminar y vaciar con confirmación.
- Aplicaciones: desinstalar una app con sus archivos. Todo va a la Papelera y se puede deshacer.
- Enlaces `miarchivos://abrir?ruta=…` y `miarchivos://mostrar?ruta=…`, y servicio «Abrir en Vitral».

| Columnas | PDF |
| --- | --- |
| ![Columnas](capturas/previa/columnas.png) | ![PDF](capturas/previa/pdf.png) |
| **Papelera** | **Desinstalar** |
| ![Papelera](capturas/papelera/papelera.png) | ![Desinstalar](capturas/papelera/desinstalar.png) |

## Compilar

Hace falta macOS 26 o posterior y las Command Line Tools con Swift 6 (no se necesita Xcode).

```bash
./build.sh
```

Deja `.build/Vitral.app` con firma ad hoc, sin instalar nada. Para instalarla en `/Applications`:

```bash
ADHOC=1 ./instalar.sh
```

Con firma ad hoc, macOS vuelve a pedir los permisos en cada versión. Si tienes un certificado de firma de código en el llavero, `FIRMA="Mi certificado" ./instalar.sh` los conserva.

## Permisos

- **Archivos y carpetas**: macOS pregunta la primera vez que se abre Escritorio, Documentos, Descargas o un disco externo.
- **Automatización › Finder**: opcional, solo para ver toda la Papelera. Lo enviado desde Vitral se ve sin permisos.
- Las páginas web, los SVG y los enlaces se previsualizan sin cargar nada de internet.
- No pide Acceso total al disco ni permisos de administrador, y no se conecta a internet por su cuenta.

## Limitaciones conocidas

- macOS 27.2.1 no deja cambiar la app que abre las carpetas: con el interruptor de Ajustes, a Vitral solo llegan «Mostrar en Finder» y los discos. Si otra app pide «mostrar» una carpeta, se abre en vez de seleccionarse.
- Para devolver los discos a Finder, macOS pide confirmación. `./volver-a-finder.sh` hace lo mismo que apagar el interruptor.
- Firma ad hoc, sin notarizar: en otro Mac, macOS avisará al abrirla.
- No desinstala apps del sistema ni las que necesitan permisos de administrador.

## Desarrollo

`Sources/Nucleo` es el motor, sin interfaz: nunca sobrescribe sin preguntar, copia con un nombre temporal y renombra al final, y entre discos compara la copia antes de mandar el original a la Papelera. `Sources/MiArchivos` es la app y `Sources/Pruebas`, el ejecutor de pruebas. El nombre visible está en `NOMBRE`; el identificador interno sigue siendo `es.miarchivos.app`.

```bash
swift run -c release Pruebas --generar datos-prueba/disco   # contenido inventado
swift run -c release Pruebas datos-prueba                   # motor de archivos
.build/Vitral.app/Contents/MacOS/Vitral --pruebas "$PWD/datos-prueba/disco" --autoprueba   # interfaz
```

- `--pruebas CARPETA` trabaja solo en esa carpeta, con Papelera falsa y preferencias en memoria. Las demás opciones (`--captura`, `--medir`, `--sistema`, `--botones`, `--vista`) están descritas en `Sources/MiArchivos/main.swift`.
- `--predeterminada estado|si|no` equivale al interruptor de Ajustes y cambia el Mac de verdad.
- Tras ejecutar la copia de `.build/`, `./olvidar-copia.sh` evita que «Abrir con» muestre dos.

## Licencia

[PolyForm Noncommercial 1.0.0](LICENSE.md): puedes usarlo, modificarlo y compartirlo, pero no con fines comerciales.

Required Notice: Copyright t0ji00
