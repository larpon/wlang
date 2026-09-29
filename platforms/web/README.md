# W in the browser

This directory contains W's playground page that compiles and runs W in the browser.
The W compiler (written in W) is transpiled with `-os wasm32_emcc`, compiled to WebAssembly via Emscripten.

The playground runs programs via W's bytecode VM in a Web Worker.

Everything runs locally in the browser - servers needed. It can even run directly in the browser
via the index.html :)

## Build

To build this you'll need `wlang` and Emscripten's `emcc`:

```bash
wlang -b c run platforms/web/build.w   # build and bundle everything needed to platforms/web/dist/
```

`dist/` is a set of static files: open `dist/index.html` directly, or serve the directory with any
http server (`python3 -m http.server -d platforms/web/dist 8080`). Nothing needs special MIME types
or headers.

Environment: `W_EXE` (W compiler to transpile with, default: the `wlang` running `build.w`), `EMCC`, `DIST`.

## Known limitations

- Programs run on the VM (`-b vm`), there is no C compiler in the browser.
- `$foreign` fns work for the libc/libm symbols in `shim/wasm_rt.c`, `$library` files and threads do not.
