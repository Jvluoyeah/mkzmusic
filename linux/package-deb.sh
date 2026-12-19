#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(dpkg --print-architecture)" = amd64
version=$(awk '/^version:/ { print $2; exit }' pubspec.yaml)
name=mikazsukis-playlist
app=com.mikazsuki.playlist
root=$(mktemp -d)
dir="$root/usr/lib/$name"
install -d "$dir" "$root/DEBIAN" "$root/usr/bin" "$root/usr/share/applications" dist
cp -a build/linux/x64/release/bundle/. "$dir/"
test -x "$dir/MikazsukisPlaylist"
test -s "$dir/lib/libapp.so"
ln -s "../lib/$name/MikazsukisPlaylist" "$root/usr/bin/$name"
install -Dm644 LICENSE "$root/usr/share/doc/$name/copyright"
for size in 48 128 256; do
  icons="$root/usr/share/icons/hicolor/${size}x${size}/apps"
  install -d "$icons"
  convert website/logo.png -resize "${size}x${size}" -background none -gravity center -extent "${size}x${size}" "$icons/$app.png"
done
desktop="$root/usr/share/applications/$app.desktop"
cat > "$desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Lunote
Name[zh]=月律
Name[zh_CN]=月律
Name[zh_TW]=月律
GenericName=Music Player
GenericName[zh_CN]=音乐播放器
Exec=$name
Icon=$app
Terminal=false
Categories=AudioVideo;Audio;Music;Player;
StartupWMClass=$app
EOF
desktop-file-validate "$desktop"
cat > "$root/DEBIAN/control" <<EOF
Package: $name
Version: $version
Architecture: amd64
Section: sound
Priority: optional
Maintainer: Jvluoyeah <Jvluoyeah@users.noreply.github.com>
Homepage: https://music.mikazsuki.top/
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Depends: libc6 (>= 2.39), libstdc++6, libgtk-3-0t64, libayatana-appindicator3-1, libgtk-layer-shell0, libmpv2, libepoxy0, liblzma5, libgl1, libegl1, libgles2, libglib2.0-0t64, libsecret-1-0, xdg-utils
Description: Lunote music player
 Play local audio and NetEase Cloud Music on Linux (Debian/Ubuntu).
EOF
chmod 755 "$root"
file="MikazsukisPlaylist-linux-amd64.deb"
dpkg-deb --root-owner-group --build "$root" "dist/$file"
dpkg-deb --info "dist/$file"
(cd dist && sha256sum "$file" > SHA256SUMS.txt)
