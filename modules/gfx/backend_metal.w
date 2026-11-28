// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The Metal backend calls Metal.framework through the Objective-C runtime of `objc.w`, it needs no headers or link
// flags and works the same on all W backends. Metal struct arguments (`MTLRegion`, `MTLClearColor`, `MTLViewport`,
// `MTLScissorRect` and `MTLSize`) are passed through `NSInvocation`.

c_mtl_metal_path :: '/System/Library/Frameworks/Metal.framework/Metal'
c_mtl_core_graphics_path :: '/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics'

c_mtl_pixel_format_rgba8 :: u64(70) // `MTLPixelFormatRGBA8Unorm`
c_mtl_pixel_format_depth32 :: u64(252) // `MTLPixelFormatDepth32Float`
c_mtl_texture_type_2d_multisample :: u64(4) // `MTLTextureType2DMultisample`
c_mtl_texture_usage_shader_read :: u64(1) // `MTLTextureUsageShaderRead`
c_mtl_texture_usage_shader_write :: u64(2) // `MTLTextureUsageShaderWrite`
c_mtl_texture_usage_render_target :: u64(4) // `MTLTextureUsageRenderTarget`
c_mtl_storage_mode_managed :: u64(1) // `MTLStorageModeManaged`, CPU copy synchronized by `synchronizeResource:`
c_mtl_storage_mode_private :: u64(2) // `MTLStorageModePrivate`
c_mtl_resource_storage_mode_shared :: u64(0) // `MTLResourceStorageModeShared` of buffers
c_mtl_load_action_load :: u64(1) // `MTLLoadActionLoad`
c_mtl_load_action_clear :: u64(2) // `MTLLoadActionClear`
c_mtl_store_action_store :: u64(1) // `MTLStoreActionStore`
c_mtl_store_action_store_and_resolve :: u64(3) // `MTLStoreActionStoreAndMultisampleResolve`
c_mtl_index_type_uint16 :: u64(0) // `MTLIndexTypeUInt16`
c_mtl_step_function_per_vertex :: u64(1) // `MTLVertexStepFunctionPerVertex`
c_mtl_command_buffer_status_error :: u64(5) // `MTLCommandBufferStatusError`
c_mtl_compute_group_size :: 8 // threads per side of a compute thread group

// `MTLVertexFormat`
c_mtl_vertex_format_uchar4_normalized :: u64(9)
c_mtl_vertex_format_float :: u64(28)
c_mtl_vertex_format_float2 :: u64(29)
c_mtl_vertex_format_float3 :: u64(30)
c_mtl_vertex_format_float4 :: u64(31)

// `MTLBlendFactor`
c_mtl_blend_factor_one :: u64(1)
c_mtl_blend_factor_source_alpha :: u64(4)
c_mtl_blend_factor_one_minus_source_alpha :: u64(5)

// `MTLPrimitiveType`
c_mtl_primitive_point :: u64(0)
c_mtl_primitive_line :: u64(1)
c_mtl_primitive_triangle :: u64(3)

c_mtl_depth_state_count :: 16 // `CompareFunc` values * depth write on or off
c_mtl_sampler_state_count :: 36 // min filter * mag filter * wrap u * wrap v

@[c_abi]
alias MetalCreateDeviceFn = fn () &void

@[c_abi]
alias MetalCopyAllDevicesFn = fn () &void

// MetalRegion mirrors `MTLRegion`, origin x, y, z and size width, height, depth.
struct MetalRegion {
	x      u64
	y      u64
	z      u64
	width  u64
	height u64
	depth  u64
}

// MetalSize mirrors `MTLSize`.
struct MetalSize {
	width  u64
	height u64
	depth  u64
}

// MetalClearColor mirrors `MTLClearColor`.
struct MetalClearColor {
	red   f64
	green f64
	blue  f64
	alpha f64
}

// MetalViewport mirrors `MTLViewport`.
struct MetalViewport {
	x      f64
	y      f64
	width  f64
	height f64
	znear  f64
	zfar   f64
}

// MetalScissorRect mirrors `MTLScissorRect`.
struct MetalScissorRect {
	x      u64
	y      u64
	width  u64
	height u64
}

// MetalVertexLayout is the vertex buffer layout of a render pipeline. A `-1` byte offset marks an absent attribute.
struct MetalVertexLayout {
	stride          int
	position_format VertexFormat
	position_offset int
	color_format    VertexFormat
	color_offset    int
	uv_offset       int
}

// MetalState is the per `Context` state of the Metal backend. Images are textures with the top row first, render
// targets have a depth texture and, with MSAA, a multisampled color texture resolved at the end of a pass. A pass is
// one command buffer, committed without waiting in `backend_end_pass`. The CPU waits for the GPU before it reads or
// writes memory the GPU uses (`wait_for_gpu`).
struct MetalState {
	objc                    ObjC
	device                  &void // `MTLDevice`
	queue                   &void // `MTLCommandQueue`
	white_texture           &void // sampled by a shader without an applied image, like the soft backend
	depth_states            [c_mtl_depth_state_count]&void // `MTLDepthStencilState`, built lazily
	sampler_states          [c_mtl_sampler_state_count]&void // `MTLSamplerState`, built lazily
	geometry_pipeline       &void // `MTLRenderPipelineState` of `backend_draw_geometry`, built lazily
	geometry_sample_count   int
	command_buffer          &void // `MTLCommandBuffer` of the current pass
	encoder                 &void // `MTLRenderCommandEncoder` of the current pass
	last_command_buffer     &void // the last committed `MTLCommandBuffer`, the queue runs them in commit order
	present_pipeline        &void // `MTLRenderPipelineState` of the window image copy into a drawable, built lazily
	pass_buffers            []&void // `MTLBuffer` of `backend_draw_geometry`, released in `backend_end_pass`
	has_raster_sample_count bool // `MTLRenderPipelineDescriptor` has `rasterSampleCount`, macOS 10.15+
}

fn backend_kind() Backend {
	return .metal
}

fn (c &Context) mtl_state() &MetalState {
	return &MetalState(c.backend_state)
}

$load './shader_msl.w'
$load './backend_metal_setup.w'
$load './backend_metal_draw.w'
$load './backend_metal_view.w'
$load './geometry_2d.w'
