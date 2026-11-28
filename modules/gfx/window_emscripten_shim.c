// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The canvas window of the `gfx` module for Emscripten builds with `-os wasm32_emcc`. JS listeners of the canvas,
// the page and the browser window translate DOM events to `WGfxEmEvent`s in a queue polled by `window_emscripten.w`.
// Positions are canvas pixels, the canvas has `devicePixelRatio` pixels per CSS pixel.

#include "window_emscripten_shim.h"

#include <emscripten.h>
#include <stdlib.h>
#include <string.h>

EM_JS_DEPS(w_gfx_window, "$stringToUTF8OnStack,$stringToUTF8,$lengthBytesUTF8,$stackSave,$stackRestore,$UTF8ToString,$FS,$MainLoop,emscripten_set_main_loop_timing");

#define W_GFX_EM_QUEUE_CAPACITY 1024

static struct WGfxEmEvent w_gfx_em_queue[W_GFX_EM_QUEUE_CAPACITY];
static int w_gfx_em_head = 0;
static int w_gfx_em_count = 0;

// w_gfx_em_is_merged_move returns 1 if `type` events of `num` replace the last queued one, there is no use for
// the positions in between of a frame.
static int w_gfx_em_is_merged_move(int32_t type, int32_t num) {
	if (w_gfx_em_count == 0) {
		return 0;
	}
	struct WGfxEmEvent *last = &w_gfx_em_queue[(w_gfx_em_head + w_gfx_em_count - 1) % W_GFX_EM_QUEUE_CAPACITY];
	if (last->type != type) {
		return 0;
	}
	return type == W_GFX_EM_MOUSE_MOVE || type == W_GFX_EM_DRAG_MOVE || type == W_GFX_EM_RESIZE
		|| type == W_GFX_EM_DISPLAY_CHANGED
		|| (type == W_GFX_EM_TOUCH_MOVE && last->num == num);
}

// w_gfx_em_new_string returns `malloc`ed memory for a string of `byte_count` bytes and its NUL, the caller fills it.
EMSCRIPTEN_KEEPALIVE char *w_gfx_em_new_string(int32_t byte_count) {
	return malloc((size_t)byte_count + 1);
}

// w_gfx_em_push queues an event, called by the JS listeners. A full queue drops the event.
EMSCRIPTEN_KEEPALIVE void w_gfx_em_push(int32_t type, float x, float y, int32_t button, int32_t num, int32_t is_repeat,
	const char *code, char *path) {
	struct WGfxEmEvent *event;
	if (w_gfx_em_is_merged_move(type, num)) {
		event = &w_gfx_em_queue[(w_gfx_em_head + w_gfx_em_count - 1) % W_GFX_EM_QUEUE_CAPACITY];
	} else {
		if (w_gfx_em_count == W_GFX_EM_QUEUE_CAPACITY) {
			free(path);
			return;
		}
		event = &w_gfx_em_queue[(w_gfx_em_head + w_gfx_em_count) % W_GFX_EM_QUEUE_CAPACITY];
		w_gfx_em_count++;
	}
	event->type = type;
	event->x = x;
	event->y = y;
	event->button = button;
	event->num = num;
	event->is_repeat = is_repeat;
	event->code[0] = 0;
	if (code != NULL) {
		strncpy(event->code, code, sizeof(event->code) - 1);
		event->code[sizeof(event->code) - 1] = 0;
	}
	event->path = path;
}

int32_t w_gfx_em_poll_event(struct WGfxEmEvent *event) {
	if (w_gfx_em_count == 0) {
		return 0;
	}
	*event = w_gfx_em_queue[w_gfx_em_head];
	w_gfx_em_head = (w_gfx_em_head + 1) % W_GFX_EM_QUEUE_CAPACITY;
	w_gfx_em_count--;
	return 1;
}

// w_gfx_em_js_canvas_init makes `Module.canvas` the canvas of the page with id `w_gfx_canvas`, or a new one.
EM_JS(int32_t, w_gfx_em_js_canvas_init, (void), {
	if (Module.wGfx) {
		return 1;
	}
	if (typeof document === 'undefined') {
		return 0;
	}
	let canvas = Module.canvas || document.getElementById('w_gfx_canvas');
	if (!canvas) {
		canvas = document.createElement('canvas');
		canvas.id = 'w_gfx_canvas';
		document.body.appendChild(canvas);
	}
	Module.canvas = canvas;
	Module.wGfx = {
		canvas: canvas,
		isOpen: false,
		isVsync: true,
		isTimingPending: false,
		hasListeners: false,
		buttons: 0,
		reportedWidth: 0,
		reportedHeight: 0,
		dropCount: 0
	};
	return 1;
});

int32_t w_gfx_em_canvas_init(void) {
	return w_gfx_em_js_canvas_init();
}

// w_gfx_em_js_add_listeners adds the listeners translating DOM events to queued events.
EM_JS(void, w_gfx_em_js_add_listeners, (void), {
	const s = Module.wGfx;
	const canvas = s.canvas;
	const push = (type, x, y, button, num) => _w_gfx_em_push(type, x, y, button, num, 0, 0, 0);
	const toPixels = (e) => {
		const rect = canvas.getBoundingClientRect();
		return [(e.clientX - rect.left) * canvas.width / Math.max(1, rect.width),
			(e.clientY - rect.top) * canvas.height / Math.max(1, rect.height)];
	};
	/* `MouseEvent.buttons` bits are left, right, middle, back and forward, the values are `input.MouseButton`s */
	const buttonOfBit = [1, 3, 2, 4, 5];
	const pushButtons = (e, x, y) => {
		const buttons = e.type === 'pointercancel' ? 0 : e.buttons;
		const changed = buttons ^ s.buttons;
		for (let bit = 0; bit < buttonOfBit.length; bit++) {
			if (changed & (1 << bit)) {
				push((buttons & (1 << bit)) ? 3 : 4, x, y, buttonOfBit[bit], 0);
			}
		}
		s.buttons = buttons;
	};
	canvas.tabIndex = 0;
	canvas.style.touchAction = 'none';
	canvas.style.userSelect = 'none';
	canvas.style.outline = 'none';
	canvas.style.webkitTapHighlightColor = 'transparent';
	canvas.addEventListener('pointerdown', (e) => {
		if (!s.isOpen) {
			return;
		}
		e.preventDefault();
		canvas.focus({preventScroll: true});
		canvas.setPointerCapture(e.pointerId);
		const [x, y] = toPixels(e);
		if (e.pointerType === 'touch') {
			push(10, x, y, 0, e.pointerId);
		} else {
			pushButtons(e, x, y);
		}
	});
	canvas.addEventListener('pointermove', (e) => {
		if (!s.isOpen) {
			return;
		}
		const [x, y] = toPixels(e);
		if (e.pointerType === 'touch') {
			push(12, x, y, 0, e.pointerId);
		} else {
			push(2, x, y, 0, 0);
			pushButtons(e, x, y);
		}
	});
	const onPointerEnd = (e) => {
		if (!s.isOpen) {
			return;
		}
		const [x, y] = toPixels(e);
		if (e.pointerType === 'touch') {
			push(11, x, y, 0, e.pointerId);
		} else {
			pushButtons(e, x, y);
		}
	};
	canvas.addEventListener('pointerup', onPointerEnd);
	canvas.addEventListener('pointercancel', onPointerEnd);
	canvas.addEventListener('contextmenu', (e) => e.preventDefault());
	canvas.addEventListener('wheel', (e) => {
		if (!s.isOpen) {
			return;
		}
		e.preventDefault();
		/* a wheel notch is about 100 pixels or 3 lines, up and right are positive */
		const per_step = e.deltaMode === 0 ? 100.0 : (e.deltaMode === 1 ? 3.0 : 1.0);
		push(5, e.deltaX / per_step, -e.deltaY / per_step, 0, 0);
	}, {passive: false});
	const isEditable = (element) => element && element !== canvas && (element.isContentEditable
		|| element.tagName === 'INPUT' || element.tagName === 'TEXTAREA' || element.tagName === 'SELECT');
	const onKey = (e, type) => {
		if (!s.isOpen || isEditable(document.activeElement)) {
			return;
		}
		const stack = stackSave();
		_w_gfx_em_push(type, 0, 0, 0, 0, e.repeat ? 1 : 0, stringToUTF8OnStack(e.code || ''), 0);
		stackRestore(stack);
		/* the browser keeps its shortcuts, `Ctrl` and `Cmd` combinations, reload, fullscreen and the developer tools */
		if (!e.ctrlKey && !e.metaKey && e.code !== 'F5' && e.code !== 'F11' && e.code !== 'F12') {
			e.preventDefault();
		}
	};
	window.addEventListener('keydown', (e) => onKey(e, 6), true);
	window.addEventListener('keyup', (e) => onKey(e, 7), true);
	window.addEventListener('focus', () => s.isOpen && push(8, 0, 0, 0, 0));
	window.addEventListener('blur', () => s.isOpen && push(9, 0, 0, 0, 0));
	const hasFiles = (e) => e.dataTransfer && Array.prototype.indexOf.call(e.dataTransfer.types, 'Files') >= 0;
	canvas.addEventListener('dragenter', (e) => {
		if (!s.isOpen || !hasFiles(e)) {
			return;
		}
		e.preventDefault();
		const [x, y] = toPixels(e);
		push(13, x, y, 0, 0);
	});
	canvas.addEventListener('dragover', (e) => {
		if (!s.isOpen || !hasFiles(e)) {
			return;
		}
		e.preventDefault();
		e.dataTransfer.dropEffect = 'copy';
		const [x, y] = toPixels(e);
		push(14, x, y, 0, 0);
	});
	canvas.addEventListener('dragleave', (e) => s.isOpen && hasFiles(e) && push(15, 0, 0, 0, 0));
	canvas.addEventListener('drop', (e) => {
		if (!s.isOpen || !hasFiles(e)) {
			return;
		}
		e.preventDefault();
		const [x, y] = toPixels(e);
		/* dropped files are copied to the file system, each drop to its own directory, names stay unique */
		const dir = '/tmp/w-gfx-drop/' + (s.dropCount++);
		FS.mkdirTree(dir);
		const files = Array.prototype.slice.call(e.dataTransfer.files);
		Promise.all(files.map((file) => file.arrayBuffer().then((buffer) => {
			const path = dir + '/' + file.name;
			FS.writeFile(path, new Uint8Array(buffer));
			return path;
		}))).then((paths) => {
			for (const path of paths) {
				const byte_count = lengthBytesUTF8(path);
				const path_ptr = _w_gfx_em_new_string(byte_count);
				stringToUTF8(path, path_ptr, byte_count + 1);
				_w_gfx_em_push(16, x, y, 0, 0, 0, 0, path_ptr);
			}
			push(17, x, y, 0, paths.length);
		});
	});
	/* resizes come in device pixels of the canvas box, a display scale change resizes too */
	s.resizeObserver = new ResizeObserver((entries) => {
		for (const entry of entries) {
			let width = 0;
			let height = 0;
			if (entry.devicePixelContentBoxSize) {
				width = entry.devicePixelContentBoxSize[0].inlineSize;
				height = entry.devicePixelContentBoxSize[0].blockSize;
			} else {
				const scale = window.devicePixelRatio || 1;
				width = Math.round(entry.contentRect.width * scale);
				height = Math.round(entry.contentRect.height * scale);
			}
			width = Math.max(1, width);
			height = Math.max(1, height);
			if (s.isOpen && (width !== s.reportedWidth || height !== s.reportedHeight)) {
				s.reportedWidth = width;
				s.reportedHeight = height;
				push(1, width, height, 0, 0);
			}
		}
	});
	try {
		s.resizeObserver.observe(canvas, {box: 'device-pixel-content-box'});
	} catch (e) {
		s.resizeObserver.observe(canvas);
	}
	const watchScale = () => {
		const query = window.matchMedia('(resolution: ' + (window.devicePixelRatio || 1) + 'dppx)');
		query.addEventListener('change', () => {
			if (s.isOpen) {
				push(18, 0, 0, 0, 0);
			}
			watchScale();
		}, {once: true});
	};
	watchScale();
	/* the viewport of the page is the display */
	window.addEventListener('resize', () => s.isOpen && push(18, 0, 0, 0, 0));
	/* a fullscreen request of the page, like the button of the default page of Emscripten, is the fullscreen of the
	   canvas. The fullscreen of Emscripten moves the canvas to a new element and sizes it behind the window */
	Module.requestFullscreen = () => {
		if (document.fullscreenElement !== canvas && canvas.requestFullscreen) {
			canvas.requestFullscreen({navigationUI: 'hide'}).catch(() => {});
		}
	};
	s.hasListeners = true;
});

// w_gfx_em_js_window_open sizes an unsized canvas to `width` x `height` CSS pixels, sets the title and returns the
// size of the canvas in pixels in `pixel_size`.
EM_JS(void, w_gfx_em_js_window_open, (int32_t width, int32_t height, const char *title, int32_t *pixel_size), {
	const s = Module.wGfx;
	const canvas = s.canvas;
	/* a canvas without a size from the page has the 300 x 150 CSS pixels of the HTML spec */
	const rect = canvas.getBoundingClientRect();
	const isSizedByPage = canvas.style.width !== '' || canvas.style.height !== '' || rect.width !== 300 || rect.height !== 150;
	if (!isSizedByPage && width > 0 && height > 0) {
		/* like a window on a desktop, the canvas fits in the viewport below its top */
		canvas.style.width = Math.max(1, Math.min(width, window.innerWidth)) + 'px';
		canvas.style.height = Math.max(1, Math.min(height, window.innerHeight - Math.max(0, rect.top))) + 'px';
	}
	const title_text = UTF8ToString(title);
	if (title_text !== '') {
		document.title = title_text;
	}
	const sized = canvas.getBoundingClientRect();
	const scale = window.devicePixelRatio || 1;
	const pixel_width = Math.max(1, Math.round(sized.width * scale));
	const pixel_height = Math.max(1, Math.round(sized.height * scale));
	canvas.width = pixel_width;
	canvas.height = pixel_height;
	s.reportedWidth = pixel_width;
	s.reportedHeight = pixel_height;
	s.buttons = 0;
	s.isOpen = true;
	HEAP32[pixel_size >> 2] = pixel_width;
	HEAP32[(pixel_size >> 2) + 1] = pixel_height;
	canvas.focus({preventScroll: true});
});

int32_t w_gfx_em_window_open(int32_t width, int32_t height, const char *title, int32_t *pixel_width, int32_t *pixel_height) {
	if (!w_gfx_em_canvas_init()) {
		return 0;
	}
	if (!EM_ASM_INT({ return Module.wGfx.hasListeners ? 1 : 0; })) {
		w_gfx_em_js_add_listeners();
	}
	int32_t pixel_size[2] = {0, 0};
	w_gfx_em_js_window_open(width, height, title, pixel_size);
	*pixel_width = pixel_size[0];
	*pixel_height = pixel_size[1];
	return 1;
}

EM_JS(void, w_gfx_em_js_window_close, (void), {
	Module.wGfx.isOpen = false;
});

void w_gfx_em_window_close(void) {
	w_gfx_em_js_window_close();
	struct WGfxEmEvent event;
	while (w_gfx_em_poll_event(&event)) {
		free(event.path);
	}
}

EM_JS(void, w_gfx_em_set_canvas_size, (int32_t width, int32_t height), {
	const canvas = Module.wGfx.canvas;
	canvas.width = width;
	canvas.height = height;
});

EM_JS(void, w_gfx_em_set_title, (const char *title), {
	document.title = UTF8ToString(title);
});

// w_gfx_em_set_icon makes the rgba8 `pixels` the icon of the page.
EM_JS(void, w_gfx_em_set_icon, (int32_t width, int32_t height, const uint8_t *pixels), {
	const icon_canvas = document.createElement('canvas');
	icon_canvas.width = width;
	icon_canvas.height = height;
	const context_2d = icon_canvas.getContext('2d');
	const image = context_2d.createImageData(width, height);
	image.data.set(HEAPU8.subarray(pixels, pixels + width * height * 4));
	context_2d.putImageData(image, 0, 0);
	let link = document.querySelector('link[rel~=icon]');
	if (!link) {
		link = document.createElement('link');
		link.rel = 'icon';
		document.head.appendChild(link);
	}
	link.href = icon_canvas.toDataURL('image/png');
});

// w_gfx_em_set_fullscreen asks the browser to show the canvas on the whole screen, or ends it.
// NOTE: browsers allow it for a few seconds after a user interaction
EM_JS(void, w_gfx_em_set_fullscreen, (int32_t is_fullscreen), {
	const canvas = Module.wGfx.canvas;
	if (is_fullscreen) {
		if (document.fullscreenElement !== canvas && canvas.requestFullscreen) {
			canvas.requestFullscreen({navigationUI: 'hide'}).catch(() => {});
		}
	} else if (document.fullscreenElement && document.exitFullscreen) {
		document.exitFullscreen().catch(() => {});
	}
});

EM_JS(int32_t, w_gfx_em_is_fullscreen, (void), {
	return document.fullscreenElement === Module.wGfx.canvas ? 1 : 0;
});

// w_gfx_em_set_vsync makes the main loop run each animation frame or as fast as possible. A main loop that does
// not run yet gets the timing before its first frame.
EM_JS(void, w_gfx_em_set_vsync, (int32_t is_vsync), {
	const s = Module.wGfx;
	s.isVsync = is_vsync !== 0;
	const apply = () => {
		if (s.isVsync) {
			_emscripten_set_main_loop_timing(1, 1);
		} else {
			_emscripten_set_main_loop_timing(0, 0);
		}
	};
	if (MainLoop.func) {
		apply();
	} else if (!s.isTimingPending) {
		s.isTimingPending = true;
		const applyOnce = () => {
			s.isTimingPending = false;
			MainLoop.preMainLoop.splice(MainLoop.preMainLoop.indexOf(applyOnce), 1);
			apply();
		};
		MainLoop.preMainLoop.push(applyOnce);
	}
});

EM_JS(int32_t, w_gfx_em_canvas_x, (void), {
	return Math.round(Module.wGfx.canvas.getBoundingClientRect().left);
});

EM_JS(int32_t, w_gfx_em_canvas_y, (void), {
	return Math.round(Module.wGfx.canvas.getBoundingClientRect().top);
});

// w_gfx_em_display writes the viewport of the page, the space a page has on the screen, as the display.
EM_JS(void, w_gfx_em_display, (struct WGfxEmDisplay *display), {
	const base = display >> 2;
	HEAP32[base] = window.innerWidth;
	HEAP32[base + 1] = window.innerHeight;
	HEAP32[base + 2] = 0;
	HEAP32[base + 3] = 0;
	HEAP32[base + 4] = window.innerWidth;
	HEAP32[base + 5] = window.innerHeight;
	HEAPF32[base + 6] = window.devicePixelRatio || 1;
});

// w_gfx_em_put_pixels shows the `width` x `height` rgba8 `pixels` on the canvas, the present of the `soft` backend.
EM_JS(void, w_gfx_em_put_pixels, (const uint8_t *pixels, int32_t width, int32_t height), {
	const s = Module.wGfx;
	if (!s.context2d) {
		s.context2d = s.canvas.getContext('2d', {alpha: false});
	}
	if (!s.image || s.image.width !== width || s.image.height !== height) {
		s.image = s.context2d.createImageData(width, height);
	}
	s.image.data.set(HEAPU8.subarray(pixels, pixels + width * height * 4));
	s.context2d.putImageData(s.image, 0, 0);
});
