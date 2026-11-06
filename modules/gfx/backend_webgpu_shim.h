// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Prototypes of the synchronous wgpu-native wrappers in `backend_webgpu_shim.c`.

#ifndef W_BACKEND_WEBGPU_SHIM_H
#define W_BACKEND_WEBGPU_SHIM_H

#include <stdint.h>

WGPUAdapter w_wgpu_request_adapter(WGPUInstance instance, int backend);
WGPUDevice w_wgpu_request_device(WGPUInstance instance, WGPUAdapter adapter);
int w_wgpu_buffer_map_read(WGPUInstance instance, WGPUDevice device, WGPUBuffer buffer, uint64_t size);

#endif
