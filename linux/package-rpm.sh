#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/stage-bundle.sh"
echo rpm > "$dir/linux-package"

# Keep the Flutter bundle intact, including the AOT snapshot and private libraries.
cat > "$work/player.spec" <<EOF_SPEC
%global debug_package %{nil}
%global __os_install_post %{nil}
%global __provides_exclude_from ^/usr/lib/$name/lib/
%global __requires_exclude ^lib(app|flutter_linux_gtk|.*_plugin)[.]so[(]|^libayatana-appindicator-glib[.]so[.]2[(]
Name: $name
Version: ${version%+*}
Release: ${version#*+}
Summary: Lunote music player
License: MIT AND GPL-3.0-only
URL: https://music.mikazsuki.top/
ExclusiveArch: x86_64
Requires: libmpv.so.2()(64bit), libsecret-1.so.0()(64bit), xdg-utils

%description
Play local audio and NetEase Cloud Music on Linux.

%install
mkdir -p "%{buildroot}"
cp -a "%{_topdir}/root/usr" "%{buildroot}/"

%files
/usr/bin/$name
/usr/lib/$name
/usr/share/applications/$app.desktop
/usr/share/icons/hicolor/*/apps/$app.png
/usr/share/doc/$name
EOF_SPEC

rpmbuild -bb --define "_topdir $work" --define "_tmppath $work" "$work/player.spec"
file=dist/MikazsukisPlaylist-linux-x86_64.rpm
cp "$work"/RPMS/x86_64/*.rpm "$file"
rpm -K --nosignature "$file"
rpm -qpR "$file"
mkdir "$work/check"
rpm2cpio "$file" | (cd "$work/check" && cpio -idm --quiet)
test -x "$work/check/usr/bin/$name"
diff -qr "$dir" "$work/check/usr/lib/$name"
