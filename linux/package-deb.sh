#!/usr/bin/env bash
set -euo pipefail
test "$(dpkg --print-architecture)" = amd64
source "$(dirname "$0")/stage-bundle.sh"
install -d "$root/DEBIAN"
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
