#!/bin/bash
# Складає AppImage зі збірки `flutter build linux --release`:
#   linux/appimage/build.sh <файл.AppImage>
# Потрібні patchelf, squashfs-tools і curl.
set -euo pipefail

out=$(realpath -m "$1")
here=$(dirname "$(realpath "$0")")
root=$(realpath "$here/../..")
bundle=$root/build/linux/x64/release/bundle
work=$root/build/appimage
app=$work/AppDir

# Частина, яка запускає AppImage. Працює без встановленої libfuse2.
runtime_url=https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64
runtime_sha256=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d

if [ ! -x "$bundle/engine/runtime/bin/java" ]; then
  echo "Спершу складіть рушій і застосунок, див. DEVELOPMENT.md" >&2
  exit 1
fi

rm -rf "$app"
mkdir -p "$app/fallback"
cp -a "$bundle/." "$app/"
# Потрібна лише Android, а тягне за собою ще одну Java.
rm -f "$app/lib/libdartjni.so"
install -m 755 "$here/AppRun" "$app/AppRun"
cp "$here/toloka_client.desktop" "$app/"
cp "$root/linux/app_icon.png" "$app/toloka_client.png"
ln -s toloka_client.png "$app/.DirIcon"

mapfile -t host < <(grep -v -e '^#' -e '^$' "$here/host-libraries.txt")
from_host() {
  local pattern
  for pattern in "${host[@]}"; do
    # shellcheck disable=SC2053
    [[ $1 == $pattern ]] && return 0
  done
  return 1
}

# ldd показує й залежності залежностей.
libraries=$(ldd "$app/toloka_client" "$app"/lib/*.so)
if grep "not found" <<< "$libraries"; then exit 1; fi
while read -r name path; do
  from_host "$name" && continue
  [ -e "$app/lib/$name" ] && continue
  case $name in
    libva.so.*|libva-*.so.*|libvdpau.so.*|libpipewire-*.so.*|libjack.so.*)
      mkdir -p "$app/fallback/$name"
      target=$app/fallback/$name/$name ;;
    *) target=$app/lib/$name ;;
  esac
  cp -L "$path" "$target"
  chmod 755 "$target"
done < <(awk '$2 == "=>" && $3 ~ /^\// { print $1, $3 }' <<< "$libraries" | sort -u)

# GPL та інші ліцензії вимагають передавати свій текст разом із бібліотеками.
# Версії потрібні, щоб знайти відповідний початковий код.
mkdir -p "$app/licenses"
cp "$root/LICENSE" "$root/THIRD_PARTY_LICENSES.md" "$app/licenses/"
while read -r name path; do
  [ -e "$app/lib/$name" ] || [ -e "$app/fallback/$name" ] || continue
  # Пакунок може знати файл за шляхом /lib або /usr/lib.
  real=$(realpath "$path")
  package=$(dpkg -S "$real" "${real#/usr}" 2>/dev/null | grep -v '^local diversion\|^diversion' |
    head -1 | cut -d: -f1 || true)
  # Бібліотеки самого застосунку не з пакунків.
  [ -n "$package" ] || continue
  cp -L "/usr/share/doc/$package/copyright" "$app/licenses/$package.txt"
  dpkg-query -W -f '${source:Package} ${source:Version} ${Package}\n' "$package"
done < <(awk '$2 == "=>" && $3 ~ /^\// { print $1, $3 }' <<< "$libraries" | sort -u) |
  sort -u > "$app/licenses/packages.txt"

# Кожна бібліотека шукає інші поруч із собою, а не там, де її складали.
for library in "$app"/lib/*.so*; do
  patchelf --set-rpath '$ORIGIN' "$library"
done
for library in "$app"/fallback/*/*; do
  patchelf --set-rpath '$ORIGIN/../../lib' "$library"
done

runtime=$work/runtime-x86_64
if ! sha256sum --status -c <<< "$runtime_sha256  $runtime" 2>/dev/null; then
  curl -fsSL --retry 3 -o "$runtime" "$runtime_url"
  sha256sum -c <<< "$runtime_sha256  $runtime"
fi

rm -f "$work/app.squashfs"
mksquashfs "$app" "$work/app.squashfs" -root-owned -noappend -no-progress -quiet \
  -comp zstd -Xcompression-level 19
mkdir -p "$(dirname "$out")"
cat "$runtime" "$work/app.squashfs" > "$out"
chmod 755 "$out"
ls -lh "$out"
