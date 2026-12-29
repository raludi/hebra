<div align="center">
<img src="macos/Lazo.svg" width="144" height="144" alt="Lazo, icono de Hebra">

# Hebra

[![macOS 15+ · Apple Silicon · Blood 0.0.26](assets/platform.svg)](#instalación)

**Memoria local en Markdown para ti y tus agentes.**

[Instalar sin compilar](#instalación) · [Conectar un agente](#conectar-un-agente) · [Benchmark](#benchmark-frente-a-obsidian) · [Comparativa](COMPARATIVA.md) · [Licencia AGPLv3](#licencia)

[![Follow me on X · @rafael_lujan_](assets/follow-x.svg)](https://x.com/rafael_lujan_)

</div>

## Para qué sirve

- **Da memoria a tus agentes** para que consulten tus notas incluso con la app cerrada.
- **Retoma un proyecto** con su ficha, las notas activas y las decisiones por revisar.
- **Busca por relevancia** con el mismo motor BM25 en la app y en la terminal.
- **Conecta tus notas** con `[[enlaces]]` y recórrelas en ambos sentidos.
- **Edita Markdown en tu Mac** con detección de conflictos al guardar.

## Benchmark frente a Obsidian

Probamos ambas CLI con **30 preguntas y 743 archivos Markdown** en un Mac con chip M4 Pro. Contamos un acierto cuando una nota esperada apareció entre los seis primeros resultados. En la segunda ronda reformulamos 21 consultas con palabras clave y mantuvimos las otras nueve.

| Búsqueda local desde la terminal | Hebra | Obsidian CLI |
| --- | ---: | ---: |
| Aciertos con la consulta original | **21/30** | 11/30 |
| Aciertos con palabras clave | **28/30** | 11/30 |
| Tiempo por consulta, mediana | **13,3 ms** | 216,5 ms |
| Tiempo por consulta, percentil 95 | **35,8 ms** | 583,7 ms |
| CPU por consulta, mediana | **36,8 ms** | 242,9 ms |
| Pico de memoria del comando | **3,0 MiB** | 28,4 MiB |

Ambas herramientas acertaron las ocho búsquedas exactas. En las conceptuales, Hebra acertó 8 de 9 y Obsidian 0 de 9. Hebra mostró el texto de hasta dos notas y Obsidian, las líneas coincidentes.

Medimos 60 consultas por herramienta tras el calentamiento. La memoria corresponde al proceso de cada comando. [Metodología, límites y resultados por tipo de búsqueda](COMPARATIVA.md#benchmark-de-búsqueda-local).

## Instalación

**macOS 15 o posterior · Apple Silicon.** La app y la CLI se instalan por separado. Ninguna requiere instalar Blood.

| Componente | [Descargas de v0.0.1](https://github.com/raludi/hebra/releases/tag/v0.0.1) | Destino predeterminado |
| --- | --- | --- |
| App de macOS | [Hebra-macos-arm64.zip](https://github.com/raludi/hebra/releases/download/v0.0.1/Hebra-macos-arm64.zip) · [SHA-256](https://github.com/raludi/hebra/releases/download/v0.0.1/Hebra-macos-arm64.zip.sha256) | `~/Applications/Hebra.app` |
| CLI para agentes | [hebra-macos-arm64.tar.gz](https://github.com/raludi/hebra/releases/download/v0.0.1/hebra-macos-arm64.tar.gz) · [SHA-256](https://github.com/raludi/hebra/releases/download/v0.0.1/hebra-macos-arm64.tar.gz.sha256) | `~/.local/bin/hebra` |

Los binarios tienen firma local ad hoc y carecen de notarización de Apple. Verifica el origen de la descarga y la suma SHA-256 con el archivo `.sha256` de la misma versión.

Para la **app**, descomprime el ZIP y copia `Hebra.app` a `~/Applications` o `/Applications`.

La **CLI** se instala desde la carpeta que contiene el paquete y su `.sha256`.

```sh
shasum -a 256 -c hebra-macos-arm64.tar.gz.sha256 &&
  mkdir -p hebra-macos-arm64 &&
  tar -xzf hebra-macos-arm64.tar.gz -C hebra-macos-arm64 &&
  ./hebra-macos-arm64/install.sh
```

El instalador admite `PREFIX` para cambiar el destino a `$PREFIX/bin`. El directorio debe estar en el `PATH` del agente.

## Conectar un agente

```sh
hebra init ~/Hebra
```

La CLI incluye una guía predeterminada. `init` la copia en `~/Hebra/HEBRA.md` y crea las carpetas que falten. Puedes adaptar las reglas y plantillas en tu copia local. Si vuelves a ejecutar `init`, se conservan tu guía y tus notas.

Añade la línea que imprime el comando a `AGENTS.md` o `CLAUDE.md`.

> Al iniciar la sesión lee solo ~/Hebra/HEBRA.md como guía de memoria. Consulta notas cuando la tarea lo requiera.

Para usar otra carpeta, define `HEBRA_HOME` con su ruta absoluta en el entorno de la terminal y del agente. Inicialízala con `hebra init "$HEBRA_HOME"`. Si la app está instalada, `hebra panel` la abre con esa misma carpeta.

### Consultas

```sh
hebra "decisión autenticación login sesiones"
hebra --project mi-proyecto
```

- Para **buscar por relevancia**, usa de tres a seis palabras clave en español e inglés. La CLI muestra hasta dos notas (máximo 4.000 caracteres por nota) y cuatro títulos más con sus rutas. Indica qué notas están archivadas y cuándo recorta el contenido.
- La opción **`--project`** devuelve la ficha `projects/project-<slug>.md` y los títulos de las notas activas con `project: "[[project-<slug>]]"`. En las decisiones (`type: decision`), avisa si `last_confirmed` falta, es inválida o tiene más de 30 días.

La búsqueda admite archivos `.md` en UTF-8 de hasta 16 MiB, con o sin cabecera. Omite archivos y carpetas ocultos, enlaces simbólicos, la guía y el antiguo `_index.md` de la raíz.

## Compilar y comprobar

Requiere Blood 0.0.26 y las herramientas de línea de comandos de Xcode con Swift.

```sh
blood pkg fetch
./build.sh
./dist/hebra --help
```

`./build.sh` genera los binarios, los paquetes y sus sumas SHA-256 en `dist/`. Con las dependencias disponibles en local, puedes usar `BLOOD_OFFLINE=1`. Para instalar la app compilada en `~/Applications`, ejecuta `./install.sh --app`.

Las pruebas de integración requieren Python 3. Las pruebas nativas cubren edición, conflictos de escritura e imágenes.

```sh
python3 tests/check.py HEBRA.md
xcrun swiftc macos/Reader.swift macos/Editor.swift tests/EditorTests.swift -o dist/test-editor
./dist/test-editor
xcrun swiftc macos/Reader.swift macos/Editor.swift macos/Images.swift tests/ImageTests.swift -o dist/test-images
./dist/test-images
```

## Licencia

Copyright © 2026 Rafael Lujan y los demás autores de Hebra.

Hebra se distribuye bajo la [GNU Affero General Public License, versión 3](LICENSE) (`AGPL-3.0-only`), sin garantía en la medida permitida por la ley.

Puedes usar y modificar Hebra, también con fines comerciales. **Enviar una pull request es voluntario.** Puedes mantener en privado los cambios que uses solo de forma local e interna.

- Si distribuyes Hebra, conserva los avisos y la licencia. Si distribuyes una versión modificada, identifica los cambios y mantén la AGPLv3. Si entregas binarios, facilita el código fuente correspondiente conforme a la sección 6.
- Si otras personas interactúan por red con tu versión modificada, ofréceles de forma visible la descarga gratuita del código fuente correspondiente, conforme a la sección 13.

Tus notas y datos personales quedan fuera de la licencia de Hebra. Mantén las notas, rutas privadas y secretos fuera de las contribuciones. Los componentes de terceros conservan sus [licencias y avisos](THIRD_PARTY_NOTICES).
