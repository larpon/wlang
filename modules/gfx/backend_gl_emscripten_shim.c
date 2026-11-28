// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The canvas of the WebGL 2 context of the `gl` backend for Emscripten builds with `-os wasm32_emcc`.

#include <emscripten.h>
#include "backend_gl_emscripten_shim.h"

// w_gfx_em_gl_canvas_init makes `Module.canvas`, the canvas of the EGL context, the canvas of the page with id
// `w_gfx_canvas`, or a new one, and returns 0 if there is no page.
EM_JS(int32_t, w_gfx_em_gl_canvas_init, (void), {
	if (Module.canvas) {
		return 1;
	}
	if (typeof document === 'undefined') {
		return 0;
	}
	let canvas = document.getElementById('w_gfx_canvas');
	if (!canvas) {
		canvas = document.createElement('canvas');
		canvas.id = 'w_gfx_canvas';
		document.body.appendChild(canvas);
	}
	Module.canvas = canvas;
	return 1;
});
