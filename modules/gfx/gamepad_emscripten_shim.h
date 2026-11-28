// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `gamepad_emscripten_shim.c`

#ifndef W_GFX_GAMEPAD_EMSCRIPTEN_SHIM_H
#define W_GFX_GAMEPAD_EMSCRIPTEN_SHIM_H

#include <stdint.h>

int32_t w_gfx_em_gamepad_slots(void);
int32_t w_gfx_em_gamepad_state(int32_t index, float *axes, int32_t *buttons);

#endif
