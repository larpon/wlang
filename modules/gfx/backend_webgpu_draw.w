// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings
$import mem

fn wgpu_vertex_wgsl(position_format VertexFormat, is_textured bool, has_color bool, a mem.Allocator) string {
	prelude :: 'struct U { mvp: mat4x4<f32>, tint: vec4<f32> };
@group(0) @binding(0) var<uniform> u: U;
struct VSOut { @builtin(position) pos: vec4<f32>, @location(0) col: vec4<f32>, @location(1) uv: vec2<f32> };
'
	color_param :: if has_color { ', @location(1) col: vec4<f32>' } else { '' }
	color_expr :: if has_color { 'col * u.tint' } else { 'u.tint' }
	uv_param :: if is_textured { ', @location(2) uv: vec2<f32>' } else { '' }
	uv_expr :: if is_textured { 'uv' } else { 'vec2<f32>(0.0, 0.0)' }
	position_param :: if position_format == .float2 {
		'@location(0) pos: vec2<f32>'
	} else if position_format == .float4 {
		'@location(0) pos: vec4<f32>'
	} else {
		'@location(0) pos: vec3<f32>'
	}
	position_expr :: if position_format == .float2 {
		'u.mvp * vec4<f32>(pos, 0.0, 1.0)'
	} else if position_format == .float4 {
		'u.mvp * pos'
	} else {
		'u.mvp * vec4<f32>(pos, 1.0)'
	}
	builder := strings.new_builder(1024, a)
	builder.write_string(prelude)
	builder.write_string('@vertex fn vs_main(')
	builder.write_string(position_param)
	builder.write_string(color_param)
	builder.write_string(uv_param)
	builder.write_string(') -> VSOut {\n\tvar o: VSOut;\n\to.pos = ')
	builder.write_string(position_expr)
	builder.write_string(';\n\to.col = ')
	builder.write_string(color_expr)
	builder.write_string(';\n\to.uv = ')
	builder.write_string(uv_expr)
	builder.write_string(';\n\treturn o;\n}\n')
	wgsl :: builder.clone(a)
	builder.free()
	return wgsl
}

fn wgpu_builtin_fragment() string {
	return '@fragment fn fs_main(in: VSOut) -> @location(0) vec4<f32> {
	return in.col;
}
'
}

fn wgpu_texture_fragment() string {
	return '@group(0) @binding(1) var t_img: texture_2d<f32>;
@group(0) @binding(2) var t_smp: sampler;
@fragment fn fs_main(in: VSOut) -> @location(0) vec4<f32> {
	return textureSample(t_img, t_smp, in.uv) * in.col;
}
'
}

fn wgpu_compare_func(compare CompareFunc) u32 {
	return match compare {
		.never { c_wgpu_compare_never }
		.less { c_wgpu_compare_less }
		.less_equal { c_wgpu_compare_less_equal }
		.greater { c_wgpu_compare_greater }
		.greater_equal { c_wgpu_compare_greater_equal }
		.equal { c_wgpu_compare_equal }
		.not_equal { c_wgpu_compare_not_equal }
		.always { c_wgpu_compare_always }
	}
}

// wgpu_depth_state returns depth state for pipeline
fn wgpu_depth_state(is_write_enabled bool, compare CompareFunc) WGPUDepthStencilState {
	stencil_face :: WGPUStencilFaceState{
		compare:     c_wgpu_compare_always
		failOp:      c_wgpu_stencil_op_keep
		depthFailOp: c_wgpu_stencil_op_keep
		passOp:      c_wgpu_stencil_op_keep
	}
	return WGPUDepthStencilState{
		format:            c_wgpu_format_depth24plus
		depthWriteEnabled: if is_write_enabled { c_wgpu_optional_bool_true } else { c_wgpu_optional_bool_false }
		depthCompare:      wgpu_compare_func(compare)
		stencilFront:      stencil_face
		stencilBack:       stencil_face
		stencilReadMask:   u32(0xffffffff)
		stencilWriteMask:  u32(0xffffffff)
	}
}

// wgpu_pass_view returns the color view a pass renders
fn wgpu_pass_view(slot &ImageSlot) &void {
	if slot.wgpu_msaa_view != nil {
		return slot.wgpu_msaa_view
	}
	return slot.wgpu_texture_view
}

// wgpu_resolve_target returns the view an MSAA pass, or `nil` if `slot` is not multisample
fn wgpu_resolve_target(slot &ImageSlot) &void {
	if slot.wgpu_msaa_view == nil {
		return nil
	}
	return slot.wgpu_texture_view
}

fn wgpu_depth_attachment(slot &ImageSlot, is_clear bool) WGPURenderPassDepthStencilAttachment {
	return WGPURenderPassDepthStencilAttachment{
		view:            slot.wgpu_depth_view
		depthLoadOp:     if is_clear { c_wgpu_load_op_clear } else { c_wgpu_load_op_load }
		depthStoreOp:    c_wgpu_store_op_store
		depthClearValue: f32(1.0)
	}
}

fn wgpu_depth_attachment_ptr(slot &ImageSlot, attachment &WGPURenderPassDepthStencilAttachment) &void {
	if slot.wgpu_depth_view == nil {
		return nil
	}
	return &void(attachment)
}

fn (c &Context) wgpu_setup_uniform_buffer(webgpu_state &WGPUState) ! {
	buffer_desc := WGPUBufferDescriptor{
		usage: c_wgpu_buffer_usage_uniform | c_wgpu_buffer_usage_copy_dst
		size:  u64(c_wgpu_uniforms_size)
	}
	uniform_buffer := wgpu_device_create_buffer(webgpu_state.device, &buffer_desc)
	if uniform_buffer == nil {
		return error('gfx: wgpuDeviceCreateBuffer (uniform) failed'@error)
	}
	webgpu_state.uniform_buffer = uniform_buffer
}

fn (c &Context) wgpu_shutdown_pipeline(webgpu_state &WGPUState) {
	webgpu_state.discard_immediate_pipelines()
	if webgpu_state.uniform_buffer != nil {
		wgpu_buffer_release(webgpu_state.uniform_buffer)
		webgpu_state.uniform_buffer = nil
	}
}

// backend_end_pass draws batched 2D primitives
fn (c &Context) backend_end_pass() {
	c.wgpu_flush_immediate()
}

fn (s &WGPUState) make_shader_module(src string) &void {
	wgsl := WGPUShaderSourceWGSL{
		chain: WGPUChainedStruct{
			sType: c_wgpu_stype_shader_source_wgsl
		}
		code:  WGPUStringView{
			data:   &char(src.str)
			length: usize(src.len)
		}
	}
	module_desc := WGPUShaderModuleDescriptor{
		nextInChain: &void(&wgsl)
	}
	return wgpu_device_create_shader_module(s.device, &module_desc)
}

fn (c &Context) backend_make_shader(slot &ShaderSlot) ! {
	if slot.desc.source == '' {
		return
	}
	program :: compile_shader(slot.desc.source, c.allocator)
	if !program.valid {
		return error('gfx: shader compile failed: ${program.err}'@error)
	}
	slot.program = program
	if program.kind == .fragment {
		slot.wgpu_wgsl = shader_to_wgsl_fragment(&program, c.allocator)
	}
}

fn (c &Context) backend_discard_shader(slot &ShaderSlot) {
	if slot.wgpu_wgsl != '' {
		c.allocator.free(slot.wgpu_wgsl.str)
		slot.wgpu_wgsl = ''
	}
	if slot.program.valid {
		program_free(&slot.program)
		slot.program.valid = false
	}
}

fn wgpu_discard_pipelines(slot &PipelineSlot) {
	if slot.wgpu_bind_group != nil {
		wgpu_bind_group_release(slot.wgpu_bind_group)
		slot.wgpu_bind_group = nil
	}
	if slot.wgpu_pipeline != nil {
		wgpu_render_pipeline_release(slot.wgpu_pipeline)
		slot.wgpu_pipeline = nil
	}
	if slot.wgpu_textured_pipeline != nil {
		wgpu_render_pipeline_release(slot.wgpu_textured_pipeline)
		slot.wgpu_textured_pipeline = nil
	}
}

fn (s &WGPUState) discard_immediate_pipelines() {
	if s.immediate_point_pipeline != nil {
		wgpu_render_pipeline_release(s.immediate_point_pipeline)
		s.immediate_point_pipeline = nil
	}
	if s.immediate_line_pipeline != nil {
		wgpu_render_pipeline_release(s.immediate_line_pipeline)
		s.immediate_line_pipeline = nil
	}
	if s.immediate_triangle_pipeline != nil {
		wgpu_render_pipeline_release(s.immediate_triangle_pipeline)
		s.immediate_triangle_pipeline = nil
	}
}

fn (c &Context) backend_discard_pipeline(slot &PipelineSlot) {
	wgpu_discard_pipelines(slot)
}

fn wgpu_vertex_format(format VertexFormat) u32 {
	if format == .float2 {
		return c_wgpu_vertex_format_float32x2
	}
	if format == .float3 {
		return c_wgpu_vertex_format_float32x3
	}
	if format == .float4 {
		return c_wgpu_vertex_format_float32x4
	}
	return c_wgpu_vertex_format_unorm8x4
}

fn wgpu_topology(primitive PrimitiveType) u32 {
	if primitive == .lines {
		return c_wgpu_topology_line
	}
	if primitive == .points {
		return c_wgpu_topology_point
	}
	return c_wgpu_topology_triangle
}

// create_pipeline returns a WGPURenderPipeline with an auto layout for the vertex
// layout and `topology`, with fragment stage `custom_fragment_src` or a built-in one.
fn (s &WGPUState) create_pipeline(position_format VertexFormat, position_offset int, color_format VertexFormat, color_offset int, uv_offset int, stride int, topology u32, custom_fragment_src string, is_textured bool, is_depth_write bool, depth_compare CompareFunc, sample_count int, a mem.Allocator) &void {
	vertex_entry_point :: 'vs_main'
	fragment_entry_point :: 'fs_main'
	fragment_src :: if custom_fragment_src != '' {
		custom_fragment_src
	} else if is_textured {
		wgpu_texture_fragment()
	} else {
		wgpu_builtin_fragment()
	}
	vertex_src :: wgpu_vertex_wgsl(position_format, is_textured, color_offset >= 0, a)
	module_src :: '${vertex_src}${fragment_src}'@(a)
	module :: s.make_shader_module(module_src)
	a.free(module_src.str)
	a.free(vertex_src.str)
	if module == nil {
		return nil
	}
	position_attribute := WGPUVertexAttribute{
		format:         wgpu_vertex_format(position_format)
		offset:         u64(position_offset)
		shaderLocation: u32(0)
	}
	color_attribute := WGPUVertexAttribute{
		format:         wgpu_vertex_format(color_format)
		offset:         u64(if color_offset >= 0 { color_offset } else { 0 })
		shaderLocation: u32(1)
	}
	uv_attribute := WGPUVertexAttribute{
		format:         c_wgpu_vertex_format_float32x2
		offset:         u64(if uv_offset >= 0 { uv_offset } else { 0 })
		shaderLocation: u32(2)
	}
	attributes := [3]WGPUVertexAttribute{}
	attributes[0] = position_attribute
	attribute_count := 1
	if color_offset >= 0 {
		attributes[attribute_count] = color_attribute
		attribute_count++
	}
	if is_textured {
		attributes[attribute_count] = uv_attribute
		attribute_count++
	}
	buffer_layout := WGPUVertexBufferLayout{
		stepMode:       c_wgpu_step_mode_vertex
		arrayStride:    u64(stride)
		attributeCount: usize(attribute_count)
		attributes:     &void(&attributes[0])
	}
	vertex_state := WGPUVertexState{
		module:      module
		entryPoint:  WGPUStringView{
			data:   &char(vertex_entry_point.str)
			length: usize(vertex_entry_point.len)
		}
		bufferCount: usize(1)
		buffers:     &void(&buffer_layout)
	}
	blend := WGPUBlendState{
		color: WGPUBlendComponent{
			operation: c_wgpu_blend_op_add
			srcFactor: c_wgpu_blend_src_alpha
			dstFactor: c_wgpu_blend_one_minus_src_alpha
		}
		alpha: WGPUBlendComponent{
			operation: c_wgpu_blend_op_add
			srcFactor: c_wgpu_blend_one
			dstFactor: c_wgpu_blend_one_minus_src_alpha
		}
	}
	color_target := WGPUColorTargetState{
		format:    c_wgpu_format_rgba8unorm
		blend:     &void(&blend)
		writeMask: c_wgpu_color_write_all
	}
	fragment_state := WGPUFragmentState{
		module:      module
		entryPoint:  WGPUStringView{
			data:   &char(fragment_entry_point.str)
			length: usize(fragment_entry_point.len)
		}
		targetCount: usize(1)
		targets:     &void(&color_target)
	}
	primitive_state := WGPUPrimitiveState{
		topology:  topology
		frontFace: c_wgpu_front_face_ccw
		cullMode:  c_wgpu_cull_mode_none
	}
	multisample_state := WGPUMultisampleState{
		count: u32(sample_count)
		mask:  u32(0xffffffff)
	}
	depth_state := wgpu_depth_state(is_depth_write, depth_compare)
	pipeline_desc := WGPURenderPipelineDescriptor{
		vertex:       vertex_state
		primitive:    primitive_state
		depthStencil: &void(&depth_state)
		multisample:  multisample_state
		fragment:     &void(&fragment_state)
	}
	render_pipeline := wgpu_device_create_render_pipeline(s.device, &pipeline_desc)
	wgpu_shader_module_release(module)
	return render_pipeline
}

fn (s &WGPUState) make_bind_group(render_pipeline &void) &void {
	return s.make_texture_bind_group(render_pipeline, nil, nil)
}

fn (s &WGPUState) make_texture_bind_group(render_pipeline &void, view &void, sampler &void) &void {
	layout := wgpu_render_pipeline_get_bind_group_layout(render_pipeline, u32(0))
	entries := [3]WGPUBindGroupEntry{}
	entries[0] = WGPUBindGroupEntry{
		binding: u32(0)
		buffer:  s.uniform_buffer
		offset:  u64(0)
		size:    u64(c_wgpu_uniforms_size)
	}
	entries[1] = WGPUBindGroupEntry{
		binding:     u32(1)
		textureView: view
	}
	entries[2] = WGPUBindGroupEntry{
		binding: u32(2)
		sampler: sampler
	}
	entry_count :: if view != nil { usize(3) } else { usize(1) }
	bind_group_desc := WGPUBindGroupDescriptor{
		layout:     layout
		entryCount: entry_count
		entries:    &void(&entries[0])
	}
	bind_group := wgpu_device_create_bind_group(s.device, &bind_group_desc)
	wgpu_bind_group_layout_release(layout)
	return bind_group
}

fn wgpu_address_mode(wrap Wrap) u32 {
	if wrap == .clamp_to_edge {
		return c_wgpu_address_mode_clamp_to_edge
	}
	if wrap == .mirrored_repeat {
		return c_wgpu_address_mode_mirror_repeat
	}
	return c_wgpu_address_mode_repeat
}

fn (c &Context) wgpu_make_sampler(webgpu_state &WGPUState) &void {
	sampler_desc := SamplerDesc{}
	slot := c.sampler_slot(c.applied_sampler) or { nil }
	if slot != nil {
		sampler_desc = slot.desc
	}
	wgpu_sampler_desc := WGPUSamplerDescriptor{
		addressModeU:  wgpu_address_mode(sampler_desc.wrap_u)
		addressModeV:  wgpu_address_mode(sampler_desc.wrap_v)
		addressModeW:  wgpu_address_mode(sampler_desc.wrap_v)
		magFilter:     if sampler_desc.mag_filter == .linear { c_wgpu_filter_mode_linear } else { c_wgpu_filter_mode_nearest }
		minFilter:     if sampler_desc.min_filter == .linear { c_wgpu_filter_mode_linear } else { c_wgpu_filter_mode_nearest }
		mipmapFilter:  c_wgpu_mipmap_filter_nearest
		lodMinClamp:   f32(0.0)
		lodMaxClamp:   f32(32.0)
		maxAnisotropy: u16(1)
	}
	return wgpu_device_create_sampler(webgpu_state.device, &wgpu_sampler_desc)
}

fn (c &Context) wgpu_applied_image() &ImageSlot {
	slot := c.image_slot(c.applied_image) or { return nil }
	return slot
}

fn (s &WGPUState) write_uniforms(mvp Mat4, tint Color) {
	uniforms := [20]f32{}
	for i := 0; i < 16; i++ {
		uniforms[i] = mvp.e[i]
	}
	uniforms[16] = f32(tint.r) / 255.0
	uniforms[17] = f32(tint.g) / 255.0
	uniforms[18] = f32(tint.b) / 255.0
	uniforms[19] = f32(tint.a) / 255.0
	wgpu_queue_write_buffer(s.queue, s.uniform_buffer, u64(0), &uniforms[0], usize(c_wgpu_uniforms_size))
}

fn (c &Context) wgpu_applied_index_buffer() &BufferSlot {
	slot := c.buffer_slot(c.applied_index_buffer) or { return nil }
	return slot
}

// wgpu_shader_wgsl returns the translated WGSL fragment function of `shader`, or ''
fn (c &Context) wgpu_shader_wgsl(shader Shader) string {
	slot := c.shader_slot(shader) or { return '' }
	return slot.wgpu_wgsl
}

fn (c &Context) backend_draw(base int, count int) {
	c.wgpu_flush_immediate() // keeps 2D and 3D draws in order
	webgpu_state := c.wgpu_state()
	pipeline_slot := c.pipeline_slot(c.applied_pipeline) or { return }
	vertex_buf := c.buffer_slot(c.applied_vertex_buffer) or { return }
	target := c.image_slot(c.pass_target) or { return }
	if target.wgpu_texture_view == nil || vertex_buf.wgpu_buffer == nil {
		return
	}
	applied_image :: c.wgpu_applied_image()
	is_textured :: pipeline_slot.uv_offset >= 0 && applied_image != nil && applied_image.wgpu_texture_view != nil
	custom_fragment_src :: c.wgpu_shader_wgsl(pipeline_slot.shader)
	// pipelines only work with targets of the sample count they are built for
	sample_count :: target.desc.sample_count
	if pipeline_slot.wgpu_sample_count != sample_count {
		wgpu_discard_pipelines(pipeline_slot)
		pipeline_slot.wgpu_sample_count = sample_count
	}
	if is_textured {
		if pipeline_slot.wgpu_textured_pipeline == nil {
			pipeline_slot.wgpu_textured_pipeline = webgpu_state.create_pipeline(pipeline_slot.position_format, pipeline_slot.position_offset, pipeline_slot.color_format, pipeline_slot.color_offset, pipeline_slot.uv_offset, pipeline_slot.stride, wgpu_topology(pipeline_slot.primitive), custom_fragment_src, true, pipeline_slot.depth_write, pipeline_slot.depth_compare, sample_count, c.allocator)
		}
	} else if pipeline_slot.wgpu_pipeline == nil {
		render_pipeline :: webgpu_state.create_pipeline(pipeline_slot.position_format, pipeline_slot.position_offset, pipeline_slot.color_format, pipeline_slot.color_offset, pipeline_slot.uv_offset, pipeline_slot.stride, wgpu_topology(pipeline_slot.primitive), custom_fragment_src, false, pipeline_slot.depth_write, pipeline_slot.depth_compare, sample_count, c.allocator)
		if render_pipeline == nil {
			return
		}
		pipeline_slot.wgpu_pipeline = render_pipeline
		pipeline_slot.wgpu_bind_group = webgpu_state.make_bind_group(render_pipeline)
	}
	render_pipeline :: if is_textured { pipeline_slot.wgpu_textured_pipeline } else { pipeline_slot.wgpu_pipeline }
	if render_pipeline == nil {
		return
	}
	// texture bind group and sampler only live one draw call
	sampler := &void(0)
	bind_group := pipeline_slot.wgpu_bind_group
	if is_textured {
		sampler = c.wgpu_make_sampler(webgpu_state)
		bind_group = webgpu_state.make_texture_bind_group(render_pipeline, applied_image.wgpu_texture_view, sampler)
	}
	webgpu_state.write_uniforms(c.uniforms.mvp, c.uniforms.tint)
	target_width :: target.desc.width
	target_height :: target.desc.height
	scissor :: c.state.scissor
	viewport :: c.state.viewport
	encoder := wgpu_device_create_command_encoder(webgpu_state.device, nil)
	color_attachment := WGPURenderPassColorAttachment{
		view:          wgpu_pass_view(target)
		resolveTarget: wgpu_resolve_target(target)
		depthSlice:    c_wgpu_depth_slice_undefined
		loadOp:        c_wgpu_load_op_load
		storeOp:       c_wgpu_store_op_store
	}
	depth_attachment := wgpu_depth_attachment(target, false)
	pass_desc := WGPURenderPassDescriptor{
		colorAttachmentCount:   usize(1)
		colorAttachments:       &void(&color_attachment)
		depthStencilAttachment: wgpu_depth_attachment_ptr(target, &depth_attachment)
	}
	pass := wgpu_command_encoder_begin_render_pass(encoder, &pass_desc)
	wgpu_render_pass_encoder_set_pipeline(pass, render_pipeline)
	wgpu_render_pass_encoder_set_bind_group(pass, u32(0), bind_group, usize(0), nil)
	viewport_x := f32(0.0)
	viewport_y := f32(0.0)
	viewport_w := f32(target_width)
	viewport_h := f32(target_height)
	if viewport.w > 0 && viewport.h > 0 {
		viewport_x = f32(viewport.x)
		viewport_y = f32(viewport.y)
		viewport_w = f32(viewport.w)
		viewport_h = f32(viewport.h)
	}
	wgpu_render_pass_encoder_set_viewport(pass, viewport_x, viewport_y, viewport_w, viewport_h, f32(0.0), f32(1.0))
	if scissor.w > 0 && scissor.h > 0 {
		wgpu_render_pass_encoder_set_scissor_rect(pass, u32(scissor.x), u32(scissor.y), u32(scissor.w), u32(scissor.h))
	} else {
		wgpu_render_pass_encoder_set_scissor_rect(pass, u32(0), u32(0), u32(target_width), u32(target_height))
	}
	wgpu_render_pass_encoder_set_vertex_buffer(pass, u32(0), vertex_buf.wgpu_buffer, u64(0), c_wgpu_whole_size)
	index_buf :: c.wgpu_applied_index_buffer()
	if index_buf != nil && index_buf.wgpu_buffer != nil {
		wgpu_render_pass_encoder_set_index_buffer(pass, index_buf.wgpu_buffer, c_wgpu_index_format_uint16, u64(0), c_wgpu_whole_size)
		wgpu_render_pass_encoder_draw_indexed(pass, u32(count), u32(1), u32(base), 0, u32(0))
	} else {
		wgpu_render_pass_encoder_draw(pass, u32(count), u32(1), u32(base), u32(0))
	}
	wgpu_render_pass_encoder_end(pass)
	commands := wgpu_command_encoder_finish(encoder, nil)
	wgpu_queue_submit(webgpu_state.queue, usize(1), &commands)
	wgpu_command_buffer_release(commands)
	wgpu_render_pass_encoder_release(pass)
	wgpu_command_encoder_release(encoder)
	if is_textured {
		wgpu_bind_group_release(bind_group)
		wgpu_sampler_release(sampler)
	}
}

fn (c &Context) backend_dispatch(program &ShaderProgram, slot &ImageSlot) ! {
	webgpu_state := c.wgpu_state()
	if slot.wgpu_texture_view == nil {
		return error('gfx: webgpu dispatch target has no texture view'@error)
	}
	wgsl :: shader_to_wgsl_compute(program, c.allocator)
	if wgsl == '' {
		return error('gfx: webgpu could not translate the compute shader to WGSL'@error)
	}
	module :: webgpu_state.make_shader_module(wgsl)
	c.allocator.free(wgsl.str)
	if module == nil {
		return error('gfx: webgpu compute shader module creation failed'@error)
	}
	compute_entry_point :: 'cs_main'
	pipeline_desc := WGPUComputePipelineDescriptor{
		compute: WGPUComputeState{
			module:     module
			entryPoint: WGPUStringView{
				data:   &char(compute_entry_point.str)
				length: usize(compute_entry_point.len)
			}
		}
	}
	compute_pipeline :: wgpu_device_create_compute_pipeline(webgpu_state.device, &pipeline_desc)
	wgpu_shader_module_release(module)
	if compute_pipeline == nil {
		return error('gfx: webgpu compute pipeline creation failed'@error)
	}
	layout :: wgpu_compute_pipeline_get_bind_group_layout(compute_pipeline, u32(0))
	entry := WGPUBindGroupEntry{
		binding:     u32(0)
		textureView: slot.wgpu_texture_view
	}
	bind_group_desc := WGPUBindGroupDescriptor{
		layout:     layout
		entryCount: usize(1)
		entries:    &void(&entry)
	}
	bind_group :: wgpu_device_create_bind_group(webgpu_state.device, &bind_group_desc)
	wgpu_bind_group_layout_release(layout)
	encoder := wgpu_device_create_command_encoder(webgpu_state.device, nil)
	pass := wgpu_command_encoder_begin_compute_pass(encoder, nil)
	wgpu_compute_pass_encoder_set_pipeline(pass, compute_pipeline)
	wgpu_compute_pass_encoder_set_bind_group(pass, u32(0), bind_group, usize(0), nil)
	wgpu_compute_pass_encoder_dispatch(pass, u32(slot.desc.width), u32(slot.desc.height), u32(1))
	wgpu_compute_pass_encoder_end(pass)
	commands := wgpu_command_encoder_finish(encoder, nil)
	wgpu_queue_submit(webgpu_state.queue, usize(1), &commands)
	wgpu_command_buffer_release(commands)
	wgpu_compute_pass_encoder_release(pass)
	wgpu_command_encoder_release(encoder)
	wgpu_bind_group_release(bind_group)
	wgpu_compute_pipeline_release(compute_pipeline)
}

fn (s &WGPUState) immediate_pipeline(topology u32, sample_count int, a mem.Allocator) &void {
	if s.immediate_sample_count != sample_count {
		s.discard_immediate_pipelines()
		s.immediate_sample_count = sample_count
	}
	if topology == c_wgpu_topology_point {
		if s.immediate_point_pipeline == nil {
			s.immediate_point_pipeline = s.create_pipeline(.float3, 0, .float4, 12, -1, c_wgpu_immediate_vertex_floats * 4, topology, '', false, false, .always, sample_count, a)
		}
		return s.immediate_point_pipeline
	}
	if topology == c_wgpu_topology_line {
		if s.immediate_line_pipeline == nil {
			s.immediate_line_pipeline = s.create_pipeline(.float3, 0, .float4, 12, -1, c_wgpu_immediate_vertex_floats * 4, topology, '', false, false, .always, sample_count, a)
		}
		return s.immediate_line_pipeline
	}
	if s.immediate_triangle_pipeline == nil {
		s.immediate_triangle_pipeline = s.create_pipeline(.float3, 0, .float4, 12, -1, c_wgpu_immediate_vertex_floats * 4, topology, '', false, false, .always, sample_count, a)
	}
	return s.immediate_triangle_pipeline
}

fn wgpu_pixel_ortho(width int, height int) Mat4 {
	ortho := mat4_identity()
	ortho.e[0] = 2.0 / f32(width)
	ortho.e[5] = -2.0 / f32(height)
	ortho.e[12] = -1.0
	ortho.e[13] = 1.0
	return ortho
}

// wgpu_draw_immediate adds `vertex_count` vertices of interleaved f32 x,y,r,g,b,a to the batch as x,y,z,r,g,b,a.
fn (c &Context) wgpu_draw_immediate(topology u32, vertices []f32, vertex_count int) {
	webgpu_state := c.wgpu_state()
	scissor :: c.state.scissor
	viewport :: c.state.viewport

	if webgpu_state.batch_vertex_count > 0
		&& (webgpu_state.batch_topology != topology || webgpu_state.batch_scissor != scissor || webgpu_state.batch_viewport != viewport) {
		c.wgpu_flush_immediate()
	}
	webgpu_state.batch_topology = topology
	webgpu_state.batch_scissor = scissor
	webgpu_state.batch_viewport = viewport
	for i := 0; i < vertex_count; i++ {
		first_float :: i * c_geometry_2d_vertex_floats
		webgpu_state.batch_vertices << vertices[first_float]
		webgpu_state.batch_vertices << vertices[first_float + 1]
		webgpu_state.batch_vertices << f32(0.0)
		for component := 2; component < c_geometry_2d_vertex_floats; component++ {
			webgpu_state.batch_vertices << vertices[first_float + component]
		}
	}
	webgpu_state.batch_vertex_count += vertex_count
	if webgpu_state.batch_vertex_count >= c_wgpu_batch_max_vertices {
		c.wgpu_flush_immediate()
	}
}

fn (c &Context) wgpu_flush_immediate() {
	webgpu_state := c.wgpu_state()
	if webgpu_state.batch_vertex_count == 0 {
		return
	}
	vertex_count :: webgpu_state.batch_vertex_count
	topology :: webgpu_state.batch_topology
	vertices :: webgpu_state.batch_vertices
	webgpu_state.batch_vertex_count = 0
	c.wgpu_submit_immediate(topology, vertices, vertex_count)
	webgpu_state.batch_vertices.len = 0
}

fn (c &Context) wgpu_submit_immediate(topology u32, vertices []f32, vertex_count int) {
	webgpu_state := c.wgpu_state()
	target := c.image_slot(c.pass_target) or { return }
	if target.wgpu_texture_view == nil {
		return
	}
	render_pipeline :: webgpu_state.immediate_pipeline(topology, target.desc.sample_count, c.allocator)
	if render_pipeline == nil {
		return
	}
	byte_size :: u64(vertex_count * c_wgpu_immediate_vertex_floats * 4)
	buffer_desc := WGPUBufferDescriptor{
		usage: c_wgpu_buffer_usage_vertex | c_wgpu_buffer_usage_copy_dst
		size:  byte_size
	}
	vertex_buf := wgpu_device_create_buffer(webgpu_state.device, &buffer_desc)
	if vertex_buf == nil {
		return
	}
	wgpu_queue_write_buffer(webgpu_state.queue, vertex_buf, u64(0), vertices.data, usize(int(byte_size)))
	ortho :: wgpu_pixel_ortho(target.desc.width, target.desc.height)
	webgpu_state.write_uniforms(ortho, rgb(255, 255, 255))
	bind_group :: webgpu_state.make_bind_group(render_pipeline)
	encoder := wgpu_device_create_command_encoder(webgpu_state.device, nil)
	color_attachment := WGPURenderPassColorAttachment{
		view:          wgpu_pass_view(target)
		resolveTarget: wgpu_resolve_target(target)
		depthSlice:    c_wgpu_depth_slice_undefined
		loadOp:        c_wgpu_load_op_load
		storeOp:       c_wgpu_store_op_store
	}
	depth_attachment := wgpu_depth_attachment(target, false)
	pass_desc := WGPURenderPassDescriptor{
		colorAttachmentCount:   usize(1)
		colorAttachments:       &void(&color_attachment)
		depthStencilAttachment: wgpu_depth_attachment_ptr(target, &depth_attachment)
	}
	pass := wgpu_command_encoder_begin_render_pass(encoder, &pass_desc)
	wgpu_render_pass_encoder_set_pipeline(pass, render_pipeline)
	wgpu_render_pass_encoder_set_bind_group(pass, u32(0), bind_group, usize(0), nil)
	scissor :: webgpu_state.batch_scissor
	if scissor.w > 0 && scissor.h > 0 {
		wgpu_render_pass_encoder_set_scissor_rect(pass, u32(scissor.x), u32(scissor.y), u32(scissor.w), u32(scissor.h))
	}
	wgpu_render_pass_encoder_set_vertex_buffer(pass, u32(0), vertex_buf, u64(0), c_wgpu_whole_size)
	wgpu_render_pass_encoder_draw(pass, u32(vertex_count), u32(1), u32(0), u32(0))
	wgpu_render_pass_encoder_end(pass)
	commands := wgpu_command_encoder_finish(encoder, nil)
	wgpu_queue_submit(webgpu_state.queue, usize(1), &commands)
	wgpu_command_buffer_release(commands)
	wgpu_render_pass_encoder_release(pass)
	wgpu_command_encoder_release(encoder)
	wgpu_bind_group_release(bind_group)
	wgpu_buffer_release(vertex_buf)
}

// backend_draw_geometry adds `vertex_count` pixel space x,y,r,g,b,a vertices of `vertices` to 2D batch
fn (c &Context) backend_draw_geometry(topology PrimitiveType, vertices []f32, vertex_count int) {
	c.wgpu_draw_immediate(wgpu_topology(topology), vertices, vertex_count)
}
