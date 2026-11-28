# Emscripten page template

`shell.html` is the default html page of W programs built via emcc / for browsers with `-os wasm32_emcc -cc emcc`.

To change the page of a program you can copy `shell.html` to a `platforms/emscripten/shell.html` (from your project root)
a modify it to your liking. You can also pass your own page directly with `-ldflags "--shell-file my_page.html"`.

**NOTE** The page needs the `{{{ SCRIPT }}}` placeholder for `emcc` to put the program and a `Module` object defined.

W's `gfx` module uses `Module.canvas`, or the HTML canvas element with id `w_gfx_canvas`.
