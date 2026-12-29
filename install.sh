#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then
    echo "Este binario requiere un Mac con Apple Silicon." >&2
    exit 1
fi
if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != "--app" ]; }; then
    echo "Uso: ./install.sh [--app]" >&2
    exit 2
fi
if [ "$#" -eq 1 ]; then
    app=Hebra.app
    if [ ! -d "$app" ]; then app=dist/Hebra.app; fi
    if [ ! -x "$app/Contents/MacOS/Hebra" ]; then
        echo "Descomprime Hebra-macos-arm64.zip junto a install.sh o ejecuta ./build.sh." >&2
        exit 1
    fi
    /usr/bin/codesign --verify --deep --strict "$app"
    dir="$HOME/Applications"
    dest="$dir/Hebra.app"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        echo "Ya existe $dest. Para actualizar, cierra Hebra y sustituye la app en Finder." >&2
        exit 1
    fi
    mkdir -p "$dir"
    /usr/bin/ditto "$app" "$dest"
    printf 'Hebra está en %s. Ábrela con Spotlight o con open "%s".\n' "$dest" "$dest"
    exit 0
fi
if [ ! -f hebra ] && [ -f dist/hebra ]; then cd dist; fi
if [ ! -f hebra ] || [ ! -f hebra.sha256 ]; then
    echo "Faltan hebra y su suma de verificación. Descomprime la distribución o ejecuta ./build.sh." >&2
    exit 1
fi
/usr/bin/shasum -a 256 -c hebra.sha256
dir="${PREFIX:-$HOME/.local}/bin"
mkdir -p "$dir"
if [ -e "$dir/hebra" ] || [ -L "$dir/hebra" ]; then
    if ! cmp -s hebra "$dir/hebra"; then
        echo "Ya hay otro ejecutable en $dir/hebra. Elige otro PREFIX o retira la versión anterior." >&2
        exit 1
    fi
else
    /usr/bin/install -m 755 hebra "$dir/hebra"
fi
printf 'Hebra está en %s/hebra\n' "$dir"
case ":$PATH:" in
    *":$dir:"*) printf 'Para empezar, ejecuta hebra init ~/Hebra\n' ;;
    *) printf 'Para empezar, ejecuta "%s/hebra" init ~/Hebra\n' "$dir" ;;
esac
