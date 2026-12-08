#!/bin/bash
# Uygulamayı Xcode olmadan derler ve build/LiveWallpaper.app paketini oluşturur.
# Kullanım: ./build.sh            -> sadece derle
#           ./build.sh install    -> derle ve ~/Applications içine kopyala
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
app="$root/build/LiveWallpaper.app"

swift build -c release --package-path "$root"
bin=$(swift build -c release --package-path "$root" --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$bin/LiveWallpaper" "$app/Contents/MacOS/LiveWallpaper"
codesign --force --sign - "$app"
echo "Derlendi: $app"

if [[ "${1:-}" == "install" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/LiveWallpaper.app"
    ditto "$app" "$HOME/Applications/LiveWallpaper.app"
    echo "Kuruldu: $HOME/Applications/LiveWallpaper.app"
fi
