// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Synchronous wrappers for the asynchronous wgpu-native request and map calls, which
// take callback-info structs by value, for `backend_webgpu.w`.

#if __has_include(<webgpu/webgpu.h>)
#include <webgpu/webgpu.h>
#include <webgpu/wgpu.h>
#else
#include <libwgpu-native/webgpu.h>
#include <libwgpu-native/wgpu.h>
#endif
#include <string.h>
#include "backend_webgpu_shim.h"

typedef struct {
	WGPUAdapter adapter;
	int done;
} WAdapterRequest;

static void w_on_adapter(WGPURequestAdapterStatus status, WGPUAdapter adapter,
	WGPUStringView message, void *userdata1, void *userdata2) {
	WAdapterRequest *request = (WAdapterRequest *)userdata1;
	if (status == WGPURequestAdapterStatus_Success) {
		request->adapter = adapter;
	}
	request->done = 1;
}

// w_wgpu_request_adapter blocks until adapter request completes and returns the adapter, or NULL.
// `backend` is a WGPUBackendType (6 is Vulkan and 0 is auto)
WGPUAdapter w_wgpu_request_adapter(WGPUInstance instance, int backend) {
	WAdapterRequest request;
	request.adapter = 0;
	request.done = 0;
	WGPURequestAdapterOptions options;
	memset(&options, 0, sizeof(options));
	options.backendType = (WGPUBackendType)backend;
	options.powerPreference = WGPUPowerPreference_HighPerformance;
	WGPURequestAdapterCallbackInfo callback_info;
	memset(&callback_info, 0, sizeof(callback_info));
	callback_info.mode = WGPUCallbackMode_AllowProcessEvents;
	callback_info.callback = w_on_adapter;
	callback_info.userdata1 = &request;
	wgpuInstanceRequestAdapter(instance, &options, callback_info);
	while (!request.done) {
		wgpuInstanceProcessEvents(instance);
	}
	return request.adapter;
}

typedef struct {
	WGPUDevice device;
	int done;
} WDeviceRequest;

static void w_on_device(WGPURequestDeviceStatus status, WGPUDevice device,
	WGPUStringView message, void *userdata1, void *userdata2) {
	WDeviceRequest *request = (WDeviceRequest *)userdata1;
	if (status == WGPURequestDeviceStatus_Success) {
		request->device = device;
	}
	request->done = 1;
}

// w_wgpu_request_device blocks until the device request with a default descriptor completes and returns the device, or NULL.
WGPUDevice w_wgpu_request_device(WGPUInstance instance, WGPUAdapter adapter) {
	WDeviceRequest request;
	request.device = 0;
	request.done = 0;
	WGPURequestDeviceCallbackInfo callback_info;
	memset(&callback_info, 0, sizeof(callback_info));
	callback_info.mode = WGPUCallbackMode_AllowProcessEvents;
	callback_info.callback = w_on_device;
	callback_info.userdata1 = &request;
	wgpuAdapterRequestDevice(adapter, NULL, callback_info);
	while (!request.done) {
		wgpuInstanceProcessEvents(instance);
	}
	return request.device;
}

typedef struct {
	int status;
	int done;
} WMapRequest;

static void w_on_map(WGPUMapAsyncStatus status, WGPUStringView message, void *userdata1, void *userdata2) {
	WMapRequest *request = (WMapRequest *)userdata1;
	request->status = (int)status;
	request->done = 1;
}

// w_wgpu_buffer_map_read maps `buffer` for reading, polling the device until it is ready, and returns WGPUMapAsyncStatus, 1 on success.
int w_wgpu_buffer_map_read(WGPUInstance instance, WGPUDevice device, WGPUBuffer buffer, uint64_t size) {
	WMapRequest request;
	request.status = 0;
	request.done = 0;
	WGPUBufferMapCallbackInfo callback_info;
	memset(&callback_info, 0, sizeof(callback_info));
	callback_info.mode = WGPUCallbackMode_AllowProcessEvents;
	callback_info.callback = w_on_map;
	callback_info.userdata1 = &request;
	wgpuBufferMapAsync(buffer, WGPUMapMode_Read, 0, (size_t)size, callback_info);
	while (!request.done) {
		wgpuDevicePoll(device, 1, NULL);
		wgpuInstanceProcessEvents(instance);
	}
	return request.status;
}
