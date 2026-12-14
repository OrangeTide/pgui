#!/bin/sh
# Package a built binary into a macOS .app bundle. Reusable: any PGUI program,
# an example or your own app, bundles the same way. The Makefile's macapp target
# calls this, but it also runs on its own.
#
# Usage:
#   make-app.sh --bin PATH --name NAME --out DIR.app [--id ID] [--icon FILE]
#               [--version V] [--plist-template FILE]
#
#   --bin   the built executable to wrap (required)
#   --name  the bundle and display name (required)
#   --out   the .app directory to write (required)
#   --id    CFBundleIdentifier (default org.pgui.<name-lowercased>)
#   --icon  a .icns, or a square .png this builds into a .icns (optional)
#   --version  CFBundleShortVersionString (default: contents of ./VERSION, else 0)
#   --plist-template  the Info.plist.in to fill (default: next to this script)
#
# The icon .png path needs iconutil and sips, which ship with macOS. Without an
# icon the bundle is still valid; Finder shows the generic app icon. This script
# only assembles a bundle; it does not sign it.
set -e

bin= name= out= id= icon= version= template=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --bin)  bin=$2; shift 2 ;;
        --name) name=$2; shift 2 ;;
        --out)  out=$2; shift 2 ;;
        --id)   id=$2; shift 2 ;;
        --icon) icon=$2; shift 2 ;;
        --version) version=$2; shift 2 ;;
        --plist-template) template=$2; shift 2 ;;
        *) echo "make-app.sh: unknown argument: $1" >&2; exit 2 ;;
    esac
done

here=$(dirname "$0")
: "${template:=$here/Info.plist.in}"

[ -n "$bin" ]  || { echo "make-app.sh: --bin is required" >&2; exit 2; }
[ -n "$name" ] || { echo "make-app.sh: --name is required" >&2; exit 2; }
[ -n "$out" ]  || { echo "make-app.sh: --out is required" >&2; exit 2; }
[ -f "$bin" ]  || { echo "make-app.sh: no such binary: $bin" >&2; exit 1; }
[ -f "$template" ] || { echo "make-app.sh: no template: $template" >&2; exit 1; }

if [ -z "$version" ]; then
    if [ -f VERSION ]; then version=$(cat VERSION); else version=0; fi
fi
if [ -z "$id" ]; then
    lower=$(printf '%s' "$name" | tr 'A-Z ' 'a-z-')
    id="org.pgui.$lower"
fi

exe=$(basename "$bin")

# Build the bundle skeleton fresh so a rebuild never keeps stale files.
rm -rf "$out"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
cp "$bin" "$out/Contents/MacOS/$exe"
chmod +x "$out/Contents/MacOS/$exe"

# The icon. A .icns is copied as is; a .png is rendered into the standard
# iconset and compiled with iconutil. Either way the bundle references App.icns.
icon_key=""
if [ -n "$icon" ]; then
    [ -f "$icon" ] || { echo "make-app.sh: no such icon: $icon" >&2; exit 1; }
    case "$icon" in
        *.icns)
            cp "$icon" "$out/Contents/Resources/App.icns"
            ;;
        *)
            command -v sips >/dev/null 2>&1 || {
                echo "make-app.sh: sips not found; cannot build an icns from a png" >&2
                exit 1; }
            command -v iconutil >/dev/null 2>&1 || {
                echo "make-app.sh: iconutil not found; cannot build an icns" >&2
                exit 1; }
            set=$(mktemp -d)/App.iconset
            mkdir -p "$set"
            for s in 16 32 128 256 512; do
                sips -z "$s" "$s"       "$icon" --out "$set/icon_${s}x${s}.png"     >/dev/null
                d=$((s * 2))
                sips -z "$d" "$d"       "$icon" --out "$set/icon_${s}x${s}@2x.png"  >/dev/null
            done
            iconutil -c icns "$set" -o "$out/Contents/Resources/App.icns"
            rm -rf "$(dirname "$set")"
            ;;
    esac
    # One line, so no newline reaches awk's -v (BSD awk rejects that). XML does
    # not care that the key and string share a line.
    icon_key='  <key>CFBundleIconFile</key><string>App</string>'
fi

# Fill the Info.plist template. The @ICON_KEY@ line is dropped when no icon was
# given, else replaced with the key above.
awk -v app="$name" -v exe="$exe" -v id="$id" -v version="$version" \
    -v icon_key="$icon_key" '
    { gsub(/@APP@/, app); gsub(/@EXE@/, exe); gsub(/@APP_ID@/, id);
      gsub(/@VERSION@/, version); }
    /@ICON_KEY@/ { if (icon_key == "") next; sub(/@ICON_KEY@/, icon_key); }
    { print }
' "$template" > "$out/Contents/Info.plist"

echo "wrote $out"
