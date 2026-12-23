#!/usr/bin/env bash
# Packs the release bundle into build/deb/lplayer_<version>_<arch>.deb.
# Run `flutter build linux --release` first.
set -euo pipefail
umask 022

root="$(cd "$(dirname "$0")/../.." && pwd)"
app_id=com.example.lplayer
arch="$(dpkg --print-architecture)"
case "$arch" in
  amd64) flutter_arch=x64 ;;
  arm64) flutter_arch=arm64 ;;
  *) echo "Unsupported architecture: $arch" >&2; exit 1 ;;
esac

bundle="$root/build/linux/$flutter_arch/release/bundle"
if [[ ! -x "$bundle/lplayer" ]]; then
  echo "No release bundle found, run: flutter build linux --release" >&2
  exit 1
fi

# 1.2.3+4 in pubspec.yaml becomes 1.2.3-4.
version="$(sed -n 's/^version: *//p' "$root/pubspec.yaml" | tr '+' '-')"
out="$root/build/deb"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pkg="$work/pkg"

install -d "$pkg/DEBIAN" "$pkg/opt/lplayer" "$pkg/usr/bin" "$out"
cp -r "$bundle/." "$pkg/opt/lplayer/"
ln -s /opt/lplayer/lplayer "$pkg/usr/bin/lplayer"
install -Dm644 "$root/linux/packaging/$app_id.desktop" \
  "$pkg/usr/share/applications/$app_id.desktop"
install -Dm644 "$root/assets/icon.svg" \
  "$pkg/usr/share/icons/hicolor/scalable/apps/$app_id.svg"

chmod -R u=rwX,go=rX "$pkg"
find "$pkg/opt/lplayer" -type f ! -name lplayer -exec chmod 644 {} +

# Read the needed packages from the binaries. EGL and GLES are loaded with
# dlopen, so they have to be listed by hand.
mkdir "$work/debian"
printf 'Source: lplayer\n\nPackage: lplayer\nArchitecture: any\n' > "$work/debian/control"
mapfile -t binaries < <(find "$pkg/opt/lplayer" -type f \( -name lplayer -o -name '*.so*' \))
depends="$(cd "$work" && dpkg-shlibdeps -O --ignore-missing-info \
  -l"$pkg/opt/lplayer/lib" "${binaries[@]}" | sed -n 's/^shlibs:Depends=//p')"
[[ -n "$depends" ]] || { echo "Could not find the dependencies" >&2; exit 1; }

cat > "$pkg/DEBIAN/control" <<EOF
Package: lplayer
Version: $version
Architecture: $arch
Maintainer: ogakdev
Installed-Size: $(du -sk --apparent-size "$pkg/opt" "$pkg/usr" | awk '{s += $1} END {print s}')
Depends: $depends, libegl1, libgles2
Recommends: va-driver-all | va-driver
Section: video
Priority: optional
Description: Video and music player
 Plays video and music with libmpv. Has a playlist, subtitles, lyrics,
 an equalizer, a visualizer and a mini player.
EOF

deb="$out/lplayer_${version}_${arch}.deb"
dpkg-deb --root-owner-group --build "$pkg" "$deb"
echo "$deb"
