@setlocal EnableExtensions
@if not defined VERBOSE_MAKE @echo off

REM make.bat bootstraps `cmd\wlang.exe` from C source seed
REM Needs git, MinGW-w64 (UCRT) gcc in PATH and the libffi MSVC binaries (see `misc/windows_deps.sh`)
REM   CC           C compiler (default: gcc)
REM   W_LIBFFI     extracted libffi directory with `ffi.h`, `libffi-8.lib` and `libffi-8.dll` (default: libffi)
REM   W_SEED_REPO  repository of W C source seeds

if not defined CC set CC=gcc
if not defined W_LIBFFI set W_LIBFFI=libffi
if not defined W_SEED_REPO set W_SEED_REPO=https://github.com/larpon/wlang-seed.git

pushd "%~dp0"

if exist seed\.git (
	git -C seed pull || goto :error
) else (
	git clone %W_SEED_REPO% seed || goto :error
)

REM mingw-w64 links `-lffi` against `ffi.lib`
if not exist "%W_LIBFFI%\ffi.lib" copy /y "%W_LIBFFI%\libffi-8.lib" "%W_LIBFFI%\ffi.lib" >nul || goto :error
copy /y "%W_LIBFFI%\libffi-8.dll" cmd\ >nul || goto :error

%CC% -std=gnu11 -w -o cmd\w0wlang.exe seed\wlang_windows_amd64.c -I"%W_LIBFFI%" -L"%W_LIBFFI%" -lffi -lkernel32 -Wl,--stack,67108864 || goto :error
cmd\w0wlang.exe -cc %CC% -cflags -I%W_LIBFFI% -ldflags "-L%W_LIBFFI% -Wl,--stack,67108864" -b c -o cmd\w1wlang.exe cmd\wlang.w || goto :error
cmd\w1wlang.exe -cc %CC% -cflags -I%W_LIBFFI% -ldflags "-L%W_LIBFFI% -Wl,--stack,67108864" -b c -o cmd\wlang.exe cmd\wlang.w || goto :error
del cmd\w0wlang.exe cmd\w1wlang.exe

cmd\wlang.exe -v
popd
exit /b 0

:error
echo make.bat failed 1>&2
popd
exit /b 1
