#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/stage-bundle.sh"
echo appImage > "$dir/linux-package"
tool=$(realpath "${1:?Provide linuxdeploy-x86_64.AppImage}")
file="$PWD/dist/MikazsukisPlaylist-linux-x86_64.AppImage"
cd "$work"
"$tool" --appimage-extract >/dev/null

# Keep data/ and lib/ beside the executable as expected by the Flutter runner.
# mpv is loaded dynamically and cannot be discovered from the runner alone.
mpv=$(ldconfig -p | awk '$1 == "libmpv.so.2" && /x86-64/ && !found {print $NF; found=1}')
test -s "$mpv"
cat > AppRun <<EOF_RUN
#!/bin/sh
base=\$(dirname "\$(readlink -f "\$0")")/usr/lib
export LD_LIBRARY_PATH="\$base/$name/lib:\$base\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
exec "\$base/$name/MikazsukisPlaylist" "\$@"
EOF_RUN
chmod +x AppRun
# The Dart AOT snapshot has no native dependencies. Keep it out of patchelf.
mv "$dir/lib/libapp.so" "$work/libapp.so"
export NO_STRIP=1
LD_LIBRARY_PATH="$dir/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
  squashfs-root/AppRun --appdir "$root" --custom-apprun AppRun \
    --exclude-library 'libayatana-appindicator-glib.so.2' \
    --exclude-library 'libflutter_linux_gtk.so' --exclude-library 'lib*_plugin.so' \
    --library "$mpv"
mv "$work/libapp.so" "$dir/lib/libapp.so"

# Reuse the pinned tool's Type 2 runtime instead of downloading a moving release.
head -c "$("$tool" --appimage-offset)" "$tool" > runtime
ARCH=x86_64 squashfs-root/plugins/linuxdeploy-plugin-appimage/usr/bin/appimagetool \
  --runtime-file "$work/runtime" "$root" "$file"
test -x "$file"
