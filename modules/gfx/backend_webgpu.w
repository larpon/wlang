// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

libwgpu :: $system_library 'wgpu_native'

$c libwgpu {
	#if __has_include(<webgpu/webgpu.h>)
	#include <webgpu/webgpu.h>
	#include <webgpu/wgpu.h>
	#else
	#include <libwgpu-native/webgpu.h>
	#include <libwgpu-native/wgpu.h>
	#endif
	#include "backend_webgpu_shim.h"
	$flag .c -I@code.dir
	$flag .c @code.dir/backend_webgpu_shim.c
}

$if @os.windows {
	$c libwgpu {
		$flag .ld -lwgpu_native.dll
	}
} $else {
	$c libwgpu {
		$flag .ld -lwgpu_native
	}
}

// `@[foreign]` structs mirror all C fields in order, so layout should match WebGPU ABI

@[foreign]
struct WGPUStringView {
	data   &char
	length usize
}

@[foreign]
struct WGPUExtent3D {
	width              u32
	height             u32
	depthOrArrayLayers u32
}

@[foreign]
struct WGPUOrigin3D {
	x u32
	y u32
	z u32
}

@[foreign]
struct WGPUColor {
	r f64
	g f64
	b f64
	a f64
}

@[foreign]
struct WGPUTextureDescriptor {
	nextInChain     &void
	label           WGPUStringView
	usage           u64
	dimension       u32
	size            WGPUExtent3D
	format          u32
	mipLevelCount   u32
	sampleCount     u32
	viewFormatCount usize
	viewFormats     &void
}

@[foreign]
struct WGPUTextureViewDescriptor {
	nextInChain     &void
	label           WGPUStringView
	format          u32
	dimension       u32
	baseMipLevel    u32
	mipLevelCount   u32
	baseArrayLayer  u32
	arrayLayerCount u32
	aspect          u32
	usage           u64
}

@[foreign]
struct WGPUBufferDescriptor {
	nextInChain      &void
	label            WGPUStringView
	usage            u64
	size             u64
	mappedAtCreation u32
}

@[foreign]
struct WGPUCommandEncoderDescriptor {
	nextInChain &void
	label       WGPUStringView
}

@[foreign]
struct WGPUCommandBufferDescriptor {
	nextInChain &void
	label       WGPUStringView
}

@[foreign]
struct WGPURenderPassColorAttachment {
	nextInChain   &void
	view          &void
	depthSlice    u32
	resolveTarget &void
	loadOp        u32
	storeOp       u32
	clearValue    WGPUColor
}

@[foreign]
struct WGPURenderPassDescriptor {
	nextInChain            &void
	label                  WGPUStringView
	colorAttachmentCount   usize
	colorAttachments       &void
	depthStencilAttachment &void
	occlusionQuerySet      &void
	timestampWrites        &void
}

@[foreign]
struct WGPUTexelCopyTextureInfo {
	texture  &void
	mipLevel u32
	origin   WGPUOrigin3D
	aspect   u32
}

@[foreign]
struct WGPUTexelCopyBufferLayout {
	offset       u64
	bytesPerRow  u32
	rowsPerImage u32
}

@[foreign]
struct WGPUTexelCopyBufferInfo {
	layout WGPUTexelCopyBufferLayout
	buffer &void
}

@[foreign]
struct WGPUChainedStruct {
	next  &void
	sType u32
}

@[foreign]
struct WGPUShaderModuleDescriptor {
	nextInChain &void
	label       WGPUStringView
}

@[foreign]
struct WGPUShaderSourceWGSL {
	chain WGPUChainedStruct
	code  WGPUStringView
}

@[foreign]
struct WGPUVertexAttribute {
	nextInChain    &void
	format         u32
	offset         u64
	shaderLocation u32
}

@[foreign]
struct WGPUVertexBufferLayout {
	nextInChain    &void
	stepMode       u32
	arrayStride    u64
	attributeCount usize
	attributes     &void
}

@[foreign]
struct WGPUVertexState {
	nextInChain   &void
	module        &void
	entryPoint    WGPUStringView
	constantCount usize
	constants     &void
	bufferCount   usize
	buffers       &void
}

@[foreign]
struct WGPUBlendComponent {
	operation u32
	srcFactor u32
	dstFactor u32
}

@[foreign]
struct WGPUBlendState {
	color WGPUBlendComponent
	alpha WGPUBlendComponent
}

@[foreign]
struct WGPUColorTargetState {
	nextInChain &void
	format      u32
	blend       &void
	writeMask   u64
}

@[foreign]
struct WGPUFragmentState {
	nextInChain   &void
	module        &void
	entryPoint    WGPUStringView
	constantCount usize
	constants     &void
	targetCount   usize
	targets       &void
}

@[foreign]
struct WGPUPrimitiveState {
	nextInChain      &void
	topology         u32
	stripIndexFormat u32
	frontFace        u32
	cullMode         u32
	unclippedDepth   u32
}

@[foreign]
struct WGPUMultisampleState {
	nextInChain            &void
	count                  u32
	mask                   u32
	alphaToCoverageEnabled u32
}

@[foreign]
struct WGPURenderPipelineDescriptor {
	nextInChain  &void
	label        WGPUStringView
	layout       &void
	vertex       WGPUVertexState
	primitive    WGPUPrimitiveState
	depthStencil &void
	multisample  WGPUMultisampleState
	fragment     &void
}

@[foreign]
struct WGPUStencilFaceState {
	compare     u32
	failOp      u32
	depthFailOp u32
	passOp      u32
}

@[foreign]
struct WGPUDepthStencilState {
	nextInChain         &void
	format              u32
	depthWriteEnabled   u32
	depthCompare        u32
	stencilFront        WGPUStencilFaceState
	stencilBack         WGPUStencilFaceState
	stencilReadMask     u32
	stencilWriteMask    u32
	depthBias           int
	depthBiasSlopeScale f32
	depthBiasClamp      f32
}

@[foreign]
struct WGPURenderPassDepthStencilAttachment {
	nextInChain       &void
	view              &void
	depthLoadOp       u32
	depthStoreOp      u32
	depthClearValue   f32
	depthReadOnly     u32
	stencilLoadOp     u32
	stencilStoreOp    u32
	stencilClearValue u32
	stencilReadOnly   u32
}

@[foreign]
struct WGPUSamplerDescriptor {
	nextInChain   &void
	label         WGPUStringView
	addressModeU  u32
	addressModeV  u32
	addressModeW  u32
	magFilter     u32
	minFilter     u32
	mipmapFilter  u32
	lodMinClamp   f32
	lodMaxClamp   f32
	compare       u32
	maxAnisotropy u16
}

@[foreign]
struct WGPUBindGroupEntry {
	nextInChain &void
	binding     u32
	buffer      &void
	offset      u64
	size        u64
	sampler     &void
	textureView &void
}

@[foreign]
struct WGPUBindGroupDescriptor {
	nextInChain &void
	label       WGPUStringView
	layout      &void
	entryCount  usize
	entries     &void
}

@[foreign]
struct WGPUComputeState {
	nextInChain   &void
	module        &void
	entryPoint    WGPUStringView
	constantCount usize
	constants     &void
}

@[foreign]
struct WGPUComputePipelineDescriptor {
	nextInChain &void
	label       WGPUStringView
	layout      &void
	compute     WGPUComputeState
}

@[foreign]
struct WGPUComputePassDescriptor {
	nextInChain     &void
	label           WGPUStringView
	timestampWrites &void
}

// WebGPU enum and flag values of `webgpu.h`
c_wgpu_format_rgba8unorm :: u32(22)
c_wgpu_format_depth24plus :: u32(46)
c_wgpu_optional_bool_false :: u32(0)
c_wgpu_optional_bool_true :: u32(1)
c_wgpu_compare_never :: u32(1)
c_wgpu_compare_less :: u32(2)
c_wgpu_compare_equal :: u32(3)
c_wgpu_compare_less_equal :: u32(4)
c_wgpu_compare_greater :: u32(5)
c_wgpu_compare_not_equal :: u32(6)
c_wgpu_compare_greater_equal :: u32(7)
c_wgpu_compare_always :: u32(8)
c_wgpu_stencil_op_keep :: u32(1)
c_wgpu_address_mode_clamp_to_edge :: u32(1)
c_wgpu_address_mode_repeat :: u32(2)
c_wgpu_address_mode_mirror_repeat :: u32(3)
c_wgpu_filter_mode_nearest :: u32(1)
c_wgpu_filter_mode_linear :: u32(2)
c_wgpu_mipmap_filter_nearest :: u32(1)
c_wgpu_texture_dimension_2d :: u32(2)
c_wgpu_view_dimension_2d :: u32(2)
c_wgpu_aspect_all :: u32(1)
c_wgpu_depth_slice_undefined :: u32(0xffffffff)
c_wgpu_backend_type_vulkan :: 6

c_wgpu_texture_usage_copy_src :: u64(1)
c_wgpu_texture_usage_copy_dst :: u64(2)
c_wgpu_texture_usage_texture_binding :: u64(4)
c_wgpu_texture_usage_storage_binding :: u64(8)
c_wgpu_texture_usage_render_attachment :: u64(16)

c_wgpu_buffer_usage_map_read :: u64(1)
c_wgpu_buffer_usage_copy_src :: u64(4)
c_wgpu_buffer_usage_copy_dst :: u64(8)
c_wgpu_buffer_usage_index :: u64(16)
c_wgpu_buffer_usage_vertex :: u64(32)
c_wgpu_buffer_usage_uniform :: u64(64)

c_wgpu_load_op_clear :: u32(2)
c_wgpu_load_op_load :: u32(1)
c_wgpu_store_op_store :: u32(1)
c_wgpu_map_async_success :: 1

c_wgpu_stype_shader_source_wgsl :: u32(2)
c_wgpu_vertex_format_float32x2 :: u32(29)
c_wgpu_vertex_format_float32x3 :: u32(30)
c_wgpu_vertex_format_float32x4 :: u32(31)
c_wgpu_vertex_format_unorm8x4 :: u32(9)
c_wgpu_step_mode_vertex :: u32(1)
c_wgpu_topology_point :: u32(1)
c_wgpu_topology_line :: u32(2)
c_wgpu_topology_triangle :: u32(4)
c_wgpu_front_face_ccw :: u32(1)
c_wgpu_cull_mode_none :: u32(1)
c_wgpu_blend_op_add :: u32(1)
c_wgpu_blend_src_alpha :: u32(5)
c_wgpu_blend_one_minus_src_alpha :: u32(6)
c_wgpu_blend_one :: u32(2)
c_wgpu_color_write_all :: u64(15)
c_wgpu_index_format_uint16 :: u32(1)
c_wgpu_whole_size :: u64(0xffffffffffffffff)

c_wgpu_batch_max_vertices :: 16384
c_wgpu_uniforms_size :: 80 // `Mat4` mvp and `vec4` tint
c_wgpu_immediate_vertex_floats :: 7 // x,y,z,r,g,b,a

fn wgpu_create_instance(desc &void) &void $foreign libwgpu 'wgpuCreateInstance'
fn wgpu_device_get_queue(device &void) &void $foreign libwgpu 'wgpuDeviceGetQueue'
fn wgpu_device_create_texture(device &void, desc &WGPUTextureDescriptor) &void $foreign libwgpu 'wgpuDeviceCreateTexture'
fn wgpu_texture_create_view(texture &void, desc &WGPUTextureViewDescriptor) &void $foreign libwgpu 'wgpuTextureCreateView'
fn wgpu_device_create_buffer(device &void, desc &WGPUBufferDescriptor) &void $foreign libwgpu 'wgpuDeviceCreateBuffer'
fn wgpu_device_create_command_encoder(device &void, desc &void) &void $foreign libwgpu 'wgpuDeviceCreateCommandEncoder'
fn wgpu_command_encoder_begin_render_pass(command_encoder &void, desc &WGPURenderPassDescriptor) &void $foreign libwgpu 'wgpuCommandEncoderBeginRenderPass'
fn wgpu_render_pass_encoder_end(pass &void) $foreign libwgpu 'wgpuRenderPassEncoderEnd'
fn wgpu_command_encoder_copy_texture_to_buffer(command_encoder &void, src &WGPUTexelCopyTextureInfo, dst &WGPUTexelCopyBufferInfo, size &WGPUExtent3D) $foreign libwgpu 'wgpuCommandEncoderCopyTextureToBuffer'
fn wgpu_command_encoder_finish(command_encoder &void, desc &void) &void $foreign libwgpu 'wgpuCommandEncoderFinish'
fn wgpu_queue_submit(queue &void, count usize, commands &&void) $foreign libwgpu 'wgpuQueueSubmit'
fn wgpu_queue_write_texture(queue &void, dst &WGPUTexelCopyTextureInfo, data &void, data_size usize, layout &WGPUTexelCopyBufferLayout, size &WGPUExtent3D) $foreign libwgpu 'wgpuQueueWriteTexture'
fn wgpu_queue_write_buffer(queue &void, buffer &void, offset u64, data &void, size usize) $foreign libwgpu 'wgpuQueueWriteBuffer'
fn wgpu_buffer_get_const_mapped_range(buffer &void, offset usize, size usize) &void $foreign libwgpu 'wgpuBufferGetConstMappedRange'
fn wgpu_buffer_unmap(buffer &void) $foreign libwgpu 'wgpuBufferUnmap'

fn wgpu_device_create_shader_module(device &void, desc &WGPUShaderModuleDescriptor) &void $foreign libwgpu 'wgpuDeviceCreateShaderModule'
fn wgpu_device_create_render_pipeline(device &void, desc &WGPURenderPipelineDescriptor) &void $foreign libwgpu 'wgpuDeviceCreateRenderPipeline'
fn wgpu_render_pipeline_get_bind_group_layout(pipeline &void, group u32) &void $foreign libwgpu 'wgpuRenderPipelineGetBindGroupLayout'
fn wgpu_device_create_bind_group(device &void, desc &WGPUBindGroupDescriptor) &void $foreign libwgpu 'wgpuDeviceCreateBindGroup'
fn wgpu_render_pass_encoder_set_pipeline(pass &void, pipeline &void) $foreign libwgpu 'wgpuRenderPassEncoderSetPipeline'
fn wgpu_render_pass_encoder_set_bind_group(pass &void, group u32, bind_group &void, dynamic_offset_count usize, dynamic_offsets &u32) $foreign libwgpu 'wgpuRenderPassEncoderSetBindGroup'
fn wgpu_render_pass_encoder_set_vertex_buffer(pass &void, slot u32, buffer &void, offset u64, size u64) $foreign libwgpu 'wgpuRenderPassEncoderSetVertexBuffer'
fn wgpu_render_pass_encoder_set_index_buffer(pass &void, buffer &void, format u32, offset u64, size u64) $foreign libwgpu 'wgpuRenderPassEncoderSetIndexBuffer'
fn wgpu_render_pass_encoder_set_viewport(pass &void, x f32, y f32, width f32, height f32, min_depth f32, max_depth f32) $foreign libwgpu 'wgpuRenderPassEncoderSetViewport'
fn wgpu_render_pass_encoder_set_scissor_rect(pass &void, x u32, y u32, width u32, height u32) $foreign libwgpu 'wgpuRenderPassEncoderSetScissorRect'
fn wgpu_render_pass_encoder_draw(pass &void, vertex_count u32, instance_count u32, first_vertex u32, first_instance u32) $foreign libwgpu 'wgpuRenderPassEncoderDraw'
fn wgpu_render_pass_encoder_draw_indexed(pass &void, index_count u32, instance_count u32, first_index u32, base_vertex int, first_instance u32) $foreign libwgpu 'wgpuRenderPassEncoderDrawIndexed'

fn wgpu_device_create_compute_pipeline(device &void, desc &WGPUComputePipelineDescriptor) &void $foreign libwgpu 'wgpuDeviceCreateComputePipeline'
fn wgpu_compute_pipeline_get_bind_group_layout(pipeline &void, group u32) &void $foreign libwgpu 'wgpuComputePipelineGetBindGroupLayout'
fn wgpu_command_encoder_begin_compute_pass(command_encoder &void, desc &void) &void $foreign libwgpu 'wgpuCommandEncoderBeginComputePass'
fn wgpu_compute_pass_encoder_set_pipeline(pass &void, pipeline &void) $foreign libwgpu 'wgpuComputePassEncoderSetPipeline'
fn wgpu_compute_pass_encoder_set_bind_group(pass &void, group u32, bind_group &void, dynamic_offset_count usize, dynamic_offsets &u32) $foreign libwgpu 'wgpuComputePassEncoderSetBindGroup'
fn wgpu_compute_pass_encoder_dispatch(pass &void, workgroup_count_x u32, workgroup_count_y u32, workgroup_count_z u32) $foreign libwgpu 'wgpuComputePassEncoderDispatchWorkgroups'
fn wgpu_compute_pass_encoder_end(pass &void) $foreign libwgpu 'wgpuComputePassEncoderEnd'
fn wgpu_compute_pipeline_release(object &void) $foreign libwgpu 'wgpuComputePipelineRelease'
fn wgpu_compute_pass_encoder_release(object &void) $foreign libwgpu 'wgpuComputePassEncoderRelease'

fn wgpu_instance_release(object &void) $foreign libwgpu 'wgpuInstanceRelease'
fn wgpu_adapter_release(object &void) $foreign libwgpu 'wgpuAdapterRelease'
fn wgpu_device_release(object &void) $foreign libwgpu 'wgpuDeviceRelease'
fn wgpu_queue_release(object &void) $foreign libwgpu 'wgpuQueueRelease'
fn wgpu_device_create_sampler(device &void, desc &WGPUSamplerDescriptor) &void $foreign libwgpu 'wgpuDeviceCreateSampler'
fn wgpu_sampler_release(object &void) $foreign libwgpu 'wgpuSamplerRelease'
fn wgpu_texture_release(object &void) $foreign libwgpu 'wgpuTextureRelease'
fn wgpu_texture_view_release(object &void) $foreign libwgpu 'wgpuTextureViewRelease'
fn wgpu_buffer_release(object &void) $foreign libwgpu 'wgpuBufferRelease'
fn wgpu_command_encoder_release(object &void) $foreign libwgpu 'wgpuCommandEncoderRelease'
fn wgpu_command_buffer_release(object &void) $foreign libwgpu 'wgpuCommandBufferRelease'
fn wgpu_render_pass_encoder_release(object &void) $foreign libwgpu 'wgpuRenderPassEncoderRelease'
fn wgpu_shader_module_release(object &void) $foreign libwgpu 'wgpuShaderModuleRelease'
fn wgpu_render_pipeline_release(object &void) $foreign libwgpu 'wgpuRenderPipelineRelease'
fn wgpu_bind_group_layout_release(object &void) $foreign libwgpu 'wgpuBindGroupLayoutRelease'
fn wgpu_bind_group_release(object &void) $foreign libwgpu 'wgpuBindGroupRelease'

// Synchronous wrappers of `backend_webgpu_shim.c`
fn w_wgpu_request_adapter(instance &void, backend int) &void $foreign libwgpu
fn w_wgpu_request_device(instance &void, adapter &void) &void $foreign libwgpu
fn w_wgpu_buffer_map_read(instance &void, device &void, buffer &void, size u64) int $foreign libwgpu

struct WGPUState {
	instance                    &void
	adapter                     &void
	device                      &void
	queue                       &void
	uniform_buffer              &void
	immediate_sample_count      int
	immediate_point_pipeline    &void
	immediate_line_pipeline     &void
	immediate_triangle_pipeline &void
	batch_vertices              []f32
	batch_vertex_count          int
	batch_topology              u32
	batch_scissor               Rect
	batch_viewport              Rect
}

fn backend_kind() Backend {
	return .webgpu
}

fn (c &Context) wgpu_state() &WGPUState {
	return &WGPUState(c.backend_state)
}

$load './shader_wgsl.w'
$load './backend_webgpu_setup.w'
$load './backend_webgpu_draw.w'
$if @os.windows {
	$load './backend_webgpu_win32.w'
}
$load './geometry_2d.w'
