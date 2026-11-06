#!/usr/bin/env bash
# TODO: port this to W at some point
#
# Download W's bootstrap, SDL3 and gfx dependencies for Windows (C compiler, libffi, SDL3, wgpu-native).
#
# Usage: ./windows_deps.sh [download dir]   (default: ./windows-deps)
# Extra curl options can be passed via CURL_OPTS, e.g. `CURL_OPTS=--proxy... ./windows_deps.sh`
set -euo pipefail

dest="${1:-windows-deps}"

# name|url|sha256
downloads=(
	"winlibs-x86_64-posix-seh-gcc-16.2.0-mingw-w64ucrt-14.0.0-r1.zip|https://github.com/brechtsanders/winlibs_mingw/releases/download/16.2.0posix-14.0.0-ucrt-r1/winlibs-x86_64-posix-seh-gcc-16.2.0-mingw-w64ucrt-14.0.0-r1.zip|c1f52294597c0b73786b2a78eb5d176d89226d2f21875eab75e783a8b1cefcc4"
	"libffi-3.8.0-x86-64bit-msvc-binaries.zip|https://github.com/libffi/libffi/releases/download/v3.8.0/libffi-3.8.0-x86-64bit-msvc-binaries.zip|afe0c12f7eb1b06086beab794a282601deaeab556f9ad66657e21a5d1f212425"
	"SDL3-devel-3.4.8-mingw.tar.gz|https://github.com/libsdl-org/SDL/releases/download/release-3.4.8/SDL3-devel-3.4.8-mingw.tar.gz|5cb2fb90b285e008206a04ba5b8ec26d1beb9dd13d1d96190e6f9056451d3582"
	"wgpu-native-29.0.1.1-windows-x86_64-gnu-release.zip|https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-windows-x86_64-gnu-release.zip|d471e3614733c1d4ddd61bfd19868356477d0d37bf531bf8c6cb64a7f579bd2a"
)

sha256_of() {
	if command -v sha256sum >/dev/null; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

mkdir -p "$dest"
for entry in "${downloads[@]}"; do
	IFS='|' read -r name url sha <<<"$entry"
	file="$dest/$name"
	if [[ -f "$file" && "$(sha256_of "$file")" == "$sha" ]]; then
		echo "ok       $name (already downloaded)"
		continue
	fi
	echo "fetching $name"
	# shellcheck disable=SC2086
	curl -fsSL --retry 3 ${CURL_OPTS:-} -o "$file.part" "$url"
	got="$(sha256_of "$file.part")"
	if [[ "$got" != "$sha" ]]; then
		echo "error: $name has SHA-256 $got, expected $sha" >&2
		rm -f "$file.part"
		exit 1
	fi
	mv "$file.part" "$file"
	echo "ok       $name"
done

cat <<EOF

Downloads ready in '$dest'

== Extract (Windows 10+) ==

  C compiler:
      tar -xf winlibs-x86_64-posix-seh-gcc-16.2.0-mingw-w64ucrt-14.0.0-r1.zip
    Put 'mingw64\\bin' in PATH (gcc.exe, libwinpthread-1.dll for threaded W programs)

  libffi:
      mkdir libffi && tar -xf libffi-3.8.0-x86-64bit-msvc-binaries.zip -C libffi
    Copy 'libffi\\libffi-8.lib' to 'libffi\\ffi.lib'
    Put 'libffi-8.dll' next to wlang.exe (or in PATH)

  SDL3:
      tar -xf SDL3-devel-3.4.8-mingw.tar.gz
    Has 'SDL3-3.4.8\\x86_64-w64-mingw32\\' (include\\, lib\\ (libSDL3.dll.a) and bin\\SDL3.dll)
    Copy 'bin\\SDL3.dll' to the W repo root and next to built SDL programs.

== Bootstrap W on Windows ==

  1. Cross-compile wlang.exe on Linux with mingw-w64, libffi extracted to '<ffi>':
       cmd/wlang -cc x86_64-w64-mingw32-gcc -os windows -cflags -I<ffi> \\
         -ldflags "-L<ffi> -Wl,--stack,67108864" -o wlang.exe cmd/wlang.w
     Put 'libffi-8.dll' and mingw-w64's 'libwinpthread-1.dll' next to wlang.exe
     ('/usr/x86_64-w64-mingw32/bin/libwinpthread-1.dll' on Linux)

  2. On Windows, from the W repo root (modules are found in '.\\modules'):
       wlang.exe -cc gcc -cflags -I<ffi> -ldflags "-L<ffi> -Wl,--stack,67108864" -o w2.exe cmd/wlang.w

  3. Run programs:
       wlang.exe run hello.w                  (VM, needs libffi-8.dll)
       wlang.exe -cc gcc -b c run hello.w    (C backend)
       wlang.exe -cc gcc -cflags -I<sdl>\\include -ldflags -L<sdl>\\lib -o demo.exe examples\\sdl\\sdl_demoscene.w
     with '<sdl>' = 'SDL3-3.4.8\\x86_64-w64-mingw32'.

== Testing Windows builds with wine on Linux (without writing to \$HOME) ==

Copy '/usr/x86_64-w64-mingw32/bin/libwinpthread-1.dll' next to the program (otherwise wine exits with code 53 / no output)

  w=/tmp/w-wine-windows; mkdir -p \$w
  env WINEPREFIX=\$w/prefix XDG_CACHE_HOME=\$w/xdg/cache XDG_CONFIG_HOME=\$w/xdg/config \\
      XDG_DATA_HOME=\$w/xdg/data WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree=;mshtml=" \\
      wine ./program.exe
EOF
