#!/bin/sh
set -eu
cd "$(dirname "$0")"
compiler=${BLOOD:-blood}
if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then
    echo "Compila en macOS con Apple Silicon." >&2
    exit 1
fi
case "$compiler" in /*) ;; */*) compiler=$PWD/$compiler ;; esac
case "$("$compiler" version)" in
  "blood 0.0.26 "*) ;;
  *) echo "Se necesita Blood 0.0.26" >&2; exit 1 ;;
esac
out=$PWD/dist
stage=$(mktemp -d /tmp/hebra-build.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
cp package.blood package.lock "$stage"
cp -R src "$stage/"
cp -R macos panel.js "$stage/"
# La cabecera y el icono de macOS comparten el mismo dibujo.
sed '/<!-- Lazo\.svg -->/r macos/Lazo.svg' panel.html > "$stage/panel.html"
# La app y la CLI comparten la versión de distribución.
/usr/bin/plutil -extract CFBundleShortVersionString raw -o "$stage/version" "$stage/macos/Info.plist"
# Los recursos del panel y la guía se enlazan como literales, sin archivos externos en ejecución.
embed() {
    printf 'fn %s() -> str { r####"' "$1"
    cat "$2"
    printf '"#### }\n'
}
{
    echo 'namespace hebra'
    embed release_version "$stage/version"
    embed guide HEBRA.md
    embed page "$stage/panel.html"
    embed script panel.js
} > "$stage/src/assets.blood"
mkdir -p "$out"
cp COMPARATIVA.md install.sh LICENSE THIRD_PARTY_NOTICES "$stage"
# El lector local trata el HTML de GitHub como texto. Conserva la guía en Markdown.
sed -n '/^# Hebra$/,$p' README.md | sed '/^<\/div>$/d' > "$stage/README.md"
mkdir "$stage/assets"
cp assets/platform.svg assets/follow-x.svg "$stage/assets/"
cd "$stage"
"$compiler" --frozen lint
"$compiler" --frozen --all-errors build --release --opt 3 -o hebra
/usr/bin/codesign --verify --strict hebra
/usr/bin/shasum -a 256 hebra > hebra.sha256
archive=hebra-macos-arm64.tar.gz
# Distribuir solo los archivos del proyecto, sin atributos del Mac de compilación.
COPYFILE_DISABLE=1 /usr/bin/tar -czf "$archive" --format ustar --no-xattrs --no-acls --no-fflags \
    --uid 0 --gid 0 --uname root --gname wheel \
    hebra hebra.sha256 install.sh README.md COMPARATIVA.md assets/platform.svg assets/follow-x.svg \
    LICENSE THIRD_PARTY_NOTICES
/usr/bin/shasum -a 256 "$archive" > "$archive.sha256"

# La ventana usa las bibliotecas del sistema y su propio ejecutable auxiliar.
app=Hebra.app/Contents
mkdir -p "$app/MacOS" "$app/Resources" Hebra.iconset
cp macos/Info.plist "$app/Info.plist"
cp hebra "$app/MacOS/hebra-engine"
cp panel.html panel.js LICENSE THIRD_PARTY_NOTICES "$app/Resources/"
xcrun swiftc -O -target arm64-apple-macosx15.0 macos/Hebra.swift macos/Reader.swift macos/Images.swift macos/Editor.swift macos/main.swift -o "$app/MacOS/Hebra"
# Genera las escalas normal y Retina directamente desde el original de 1024 px.
/usr/bin/sips --setProperty format png macos/Lazo.svg --out Lazo.png >/dev/null
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [ "$scale" -eq 2 ]; then suffix="@2x"; fi
        pixels=$((size * scale))
        /usr/bin/sips --resampleHeightWidth "$pixels" "$pixels" Lazo.png \
            --out "Hebra.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns Hebra.iconset -o "$app/Resources/Hebra.icns"
codesign --force --sign - --timestamp=none --identifier app.hebra.mac.engine "$app/MacOS/hebra-engine"
codesign --force --sign - --timestamp=none Hebra.app
codesign --verify --deep --strict Hebra.app
zip=Hebra-macos-arm64.zip
/usr/bin/zip -q -X -r "$zip" Hebra.app
shasum -a 256 "$zip" > "$zip.sha256"
ditto Hebra.app "$out/Hebra.app"
cp hebra.sha256 "$archive" "$archive.sha256" "$zip" "$zip.sha256" "$out/"
cp hebra "$out/.hebra-new"
mv -f "$out/.hebra-new" "$out/hebra"
