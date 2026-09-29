# TODO: port this to W at some point
DIR=/tmp/w-wine-windows; mkdir -p "$DIR/inc" "$DIR/wine" && ln -sfn /usr/include/SDL3 "$DIR/inc/SDL3"

cmd/wlang --cc=x86_64-w64-mingw32-gcc --os=windows --cflags=-I$DIR/inc --ldflags=-L$PWD \
  -d autostart -d demo -d auto_quit=8 -o $DIR/dogfight.exe examples/dogfight/dogfight.w
cp SDL3.dll /usr/x86_64-w64-mingw32/bin/libwinpthread-1.dll $DIR/

env WINEPREFIX=$DIR/wine/prefix XDG_CACHE_HOME=$DIR/wine/xdg/cache XDG_CONFIG_HOME=$DIR/wine/xdg/config \
  XDG_DATA_HOME=$DIR/wine/xdg/data WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree=;mshtml=" \
  wine $DIR/dogfight.exe --local
