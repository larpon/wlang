// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Gamepads of the `gfx` module for Emscripten builds with `-os wasm32_emcc`, the Gamepad API of the browser.
// NOTE: browsers show a gamepad to the page after one of its buttons is pressed on the page

#include "gamepad_emscripten_shim.h"

#include <emscripten.h>

// w_gfx_em_gamepad_slots returns the number of gamepad slots of the browser.
EM_JS(int32_t, w_gfx_em_gamepad_slots, (void), {
	return (typeof navigator !== 'undefined' && navigator.getGamepads) ? navigator.getGamepads().length : 0;
});

// w_gfx_em_gamepad_state writes 8 axes and a bit mask of 11 buttons of gamepad `index` in the order the Linux
// joystick API numbers an Xbox gamepad, and returns 0 if the gamepad is not connected. A gamepad without the
// standard mapping of the Gamepad API has its axes and buttons in the order of the device.
EM_JS(int32_t, w_gfx_em_gamepad_state, (int32_t index, float *axes, int32_t *buttons), {
	const pads = (typeof navigator !== 'undefined' && navigator.getGamepads) ? navigator.getGamepads() : [];
	const pad = pads[index];
	if (!pad || !pad.connected) {
		return 0;
	}
	const value = (i) => pad.buttons[i] ? pad.buttons[i].value : 0;
	const pressed = (i) => (pad.buttons[i] && pad.buttons[i].pressed) ? 1 : 0;
	const axis = (i) => pad.axes[i] || 0;
	const base = axes >> 2;
	let mask = 0;
	if (pad.mapping === 'standard') {
		/* left stick, left trigger, right stick, right trigger from -1 released to 1 pressed, dpad x and y */
		HEAPF32[base] = axis(0);
		HEAPF32[base + 1] = axis(1);
		HEAPF32[base + 2] = value(6) * 2 - 1;
		HEAPF32[base + 3] = axis(2);
		HEAPF32[base + 4] = axis(3);
		HEAPF32[base + 5] = value(7) * 2 - 1;
		HEAPF32[base + 6] = pressed(15) - pressed(14);
		HEAPF32[base + 7] = pressed(13) - pressed(12);
		/* A, B, X, Y, left and right shoulder, back, start, guide, left and right stick */
		const order = [0, 1, 2, 3, 4, 5, 8, 9, 16, 10, 11];
		for (let i = 0; i < order.length; i++) {
			if (pressed(order[i])) {
				mask |= 1 << i;
			}
		}
	} else {
		for (let i = 0; i < 8; i++) {
			HEAPF32[base + i] = axis(i);
		}
		for (let i = 0; i < Math.min(pad.buttons.length, 31); i++) {
			if (pressed(i)) {
				mask |= 1 << i;
			}
		}
	}
	HEAP32[buttons >> 2] = mask;
	return 1;
});
