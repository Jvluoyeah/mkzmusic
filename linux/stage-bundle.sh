#!/usr/bin/env bash
# Shared staging for Linux package scripts. Source this file in a fresh shell.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -m)" = x86_64
version=$(awk '/^version:/ { print $2; exit }' pubspec.yaml)
name=mikazsukis-playlist
app=com.mikazsuki.playlist
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root="$work/root"
dir="$root/usr/lib/$name"
install -d "$dir" "$root/usr/bin" "$root/usr/share/applications" dist
cp -a build/linux/x64/release/bundle/. "$dir/"
test -x "$dir/MikazsukisPlaylist"
test -s "$dir/lib/libapp.so"
ln -s "../lib/$name/MikazsukisPlaylist" "$root/usr/bin/$name"
install -Dm644 LICENSE "$root/usr/share/doc/$name/copyright"
for size in 48 128 256 512; do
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
Keywords=music;player;netease;lunote;音乐;播放器;网易云;月律;
StartupNotify=true
SingleMainWindow=true
StartupWMClass=$app
X-GNOME-UsesNotifications=true
EOF
desktop-file-validate "$desktop"
