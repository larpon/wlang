// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// backend_end_pass resolves the multisampled color of an MSAA target into its plain texture.
fn (c &Context) backend_end_pass() {
	d3d_state :: c.dx_state()
	target :: c.image_slot(c.pass_target) or { return }
	if target.dx_texture != nil {
		dx_resolve(d3d_state.shim_context, target.dx_texture)
	}
}

fn (c &Context) backend_make_buffer(slot &BufferSlot) ! {
	d3d_state :: c.dx_state()
	buffer :: dx_make_buffer(d3d_state.shim_context, slot.desc.size, &u8(slot.desc.data))
	if buffer == nil {
		return error('gfx: D3D12 CreateCommittedResource (buffer) failed'@error)
	}
	slot.dx_buffer = buffer
}

fn (c &Context) backend_discard_buffer(slot &BufferSlot) {
	if slot.dx_buffer != nil {
		dx_discard_buffer(slot.dx_buffer)
		slot.dx_buffer = nil
	}
}

fn (c &Context) backend_update_buffer(slot &BufferSlot, data &void, size int) {
	dx_update_buffer(slot.dx_buffer, &u8(data), size)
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
		slot.dx_ps_hlsl = shader_to_hlsl_fragment(&program, c.allocator)
	}
}

fn (c &Context) backend_discard_shader(slot &ShaderSlot) {
	if slot.dx_ps_hlsl != '' {
		c.allocator.free(slot.dx_ps_hlsl.str)
		slot.dx_ps_hlsl = ''
	}
	if slot.program.valid {
		program_free(&slot.program)
		slot.program.valid = false
	}
}

fn (c &Context) backend_discard_pipeline(slot &PipelineSlot) {
	if slot.dx_pipeline != nil {
		dx_discard_pipeline(slot.dx_pipeline)
		slot.dx_pipeline = nil
	}
}

// dx_shader_hlsl returns a translated HLSL pixel function of `shader`, or '' for a stale handle or built-in shader.
fn (c &Context) dx_shader_hlsl(shader Shader) string {
	slot :: c.shader_slot(shader) or { return '' }
	return slot.dx_ps_hlsl
}

// dx_make_slot_pipeline returns a D3D12 pipeline for vertex layout, primitive, depth state and fragment shader of `pipeline_slot`, or `nil`.
// `nil` for example if HLSL does not compile...
fn (c &Context) dx_make_slot_pipeline(d3d_state &DXState, pipeline_slot &PipelineSlot) &void {
	hlsl :: c.dx_shader_hlsl(pipeline_slot.shader)
	ps_hlsl := &char(nil)
	if hlsl != '' {
		ps_hlsl = &char(hlsl.str)
	}
	position_components :: match pipeline_slot.position_format {
		.float2 { 2 }
		.float3 { 3 }
		else { 4 }
	}
	primitive :: match pipeline_slot.primitive {
		.points { 0 }
		.lines { 1 }
		.triangles { 2 }
	}
	is_color_ubyte4n :: if pipeline_slot.color_format == .ubyte4n { 1 } else { 0 }
	is_depth_write :: if pipeline_slot.depth_write { 1 } else { 0 }
	return dx_make_pipeline(d3d_state.shim_context, ps_hlsl, pipeline_slot.position_offset, position_components, pipeline_slot.color_offset, is_color_ubyte4n, pipeline_slot.uv_offset, primitive, is_depth_write, int(pipeline_slot.depth_compare))
}

// dx_wrap_mode returns the `dx_draw_pipeline` wrap mode of `wrap`. 0 = repeat, 1 = clamp, 2 = mirrored.
fn dx_wrap_mode(wrap Wrap) int {
	return match wrap {
		.repeat { 0 }
		.clamp_to_edge { 1 }
		.mirrored_repeat { 2 }
	}
}

fn (c &Context) backend_draw(base int, count int) {
	d3d_state := c.dx_state()
	pipeline_slot := c.pipeline_slot(c.applied_pipeline) or { return }
	vertex_buf :: c.buffer_slot(c.applied_vertex_buffer) or { return }
	target :: c.image_slot(c.pass_target) or { return }
	if target.dx_texture == nil || vertex_buf.dx_buffer == nil {
		return
	}
	if pipeline_slot.dx_pipeline == nil {
		pipeline_slot.dx_pipeline = c.dx_make_slot_pipeline(d3d_state, pipeline_slot)
		if pipeline_slot.dx_pipeline == nil {
			return
		}
	}
	index_buf := &void(nil)
	index_buf_size := 0
	index_slot := c.buffer_slot(c.applied_index_buffer) or { nil }
	if index_slot != nil && index_slot.dx_buffer != nil {
		index_buf = index_slot.dx_buffer
		index_buf_size = index_slot.desc.size
	}
	// white texel, like the soft backend
	texture := &void(nil)
	image_slot :: c.image_slot(c.applied_image) or { nil }
	if image_slot != nil && pipeline_slot.uv_offset >= 0 {
		texture = image_slot.dx_texture
	}
	sampler_desc := SamplerDesc{}
	sampler_slot :: c.sampler_slot(c.applied_sampler) or { nil }
	if sampler_slot != nil {
		sampler_desc = sampler_slot.desc
	}
	sampler_params := [4]int{}
	sampler_params[0] = if sampler_desc.min_filter == .linear { 1 } else { 0 }
	sampler_params[1] = if sampler_desc.mag_filter == .linear { 1 } else { 0 }
	sampler_params[2] = dx_wrap_mode(sampler_desc.wrap_u)
	sampler_params[3] = dx_wrap_mode(sampler_desc.wrap_v)
	// x, y, w, h of the viewport, then of the scissor
	viewport_and_scissor := [8]int{}
	viewport_and_scissor[2] = target.desc.width
	viewport_and_scissor[3] = target.desc.height
	viewport :: c.state.viewport
	if viewport.w > 0 && viewport.h > 0 {
		viewport_and_scissor[0] = viewport.x
		viewport_and_scissor[1] = viewport.y
		viewport_and_scissor[2] = viewport.w
		viewport_and_scissor[3] = viewport.h
	}
	viewport_and_scissor[6] = target.desc.width
	viewport_and_scissor[7] = target.desc.height
	scissor :: c.state.scissor
	if scissor.w > 0 && scissor.h > 0 {
		viewport_and_scissor[4] = scissor.x
		viewport_and_scissor[5] = scissor.y
		viewport_and_scissor[6] = scissor.w
		viewport_and_scissor[7] = scissor.h
	}
	constants := [20]f32{}
	for i := 0; i < 16; i++ {
		constants[i] = c.uniforms.mvp.e[i]
	}
	tint :: c.uniforms.tint
	constants[16] = f32(tint.r) / 255.0
	constants[17] = f32(tint.g) / 255.0
	constants[18] = f32(tint.b) / 255.0
	constants[19] = f32(tint.a) / 255.0
	dx_draw_pipeline(d3d_state.shim_context, target.dx_texture, pipeline_slot.dx_pipeline, vertex_buf.dx_buffer, vertex_buf.desc.size, pipeline_slot.stride, index_buf, index_buf_size, base, count, &constants[0], texture, &sampler_params[0], &viewport_and_scissor[0])
}

fn (c &Context) backend_dispatch(program &ShaderProgram, slot &ImageSlot) ! {
	d3d_state :: c.dx_state()
	if slot.dx_texture == nil {
		return error('gfx: dx dispatch target has no texture'@error)
	}
	hlsl :: shader_to_hlsl_compute(program, c.allocator)
	if hlsl == '' {
		return error('gfx: dx could not translate the compute shader to HLSL'@error)
	}
	is_dispatched :: dx_dispatch(d3d_state.shim_context, slot.dx_texture, slot.desc.width, slot.desc.height, &char(hlsl.str)) != 0
	c.allocator.free(hlsl.str)
	if !is_dispatched {
		return error('gfx: dx compute shader build failed'@error)
	}
}

c_dx_immediate_vertex_floats :: 7 // x,y,z,r,g,b,a

// dx_pixel_ortho returns a matrix mapping top-down pixel space `w` x `h` to D3D clip space with y up, so pixel 0,0 is the top-left.
fn dx_pixel_ortho(width int, height int) Mat4 {
	ortho := mat4_identity()
	ortho.e[0] = 2.0 / f32(width)
	ortho.e[5] = -2.0 / f32(height)
	ortho.e[12] = -1.0
	ortho.e[13] = 1.0
	return ortho
}

// dx_draw_immediate uploads `vertex_count` vertices of interleaved f32 x,y,z,r,g,b,a and draws them in pixel space with `topology` (0 points, 1 lines or 2 triangles).
fn (c &Context) dx_draw_immediate(topology int, vertices []f32, vertex_count int) {
	d3d_state :: c.dx_state()
	target :: c.image_slot(c.pass_target) or { return }
	if target.dx_texture == nil {
		return
	}
	vertex_buffer :: dx_make_buffer(d3d_state.shim_context, vertex_count * c_dx_immediate_vertex_floats * 4, &u8(vertices.data))
	if vertex_buffer == nil {
		return
	}
	ortho :: dx_pixel_ortho(target.desc.width, target.desc.height)
	white_tint := [f32(1.0), 1.0, 1.0, 1.0]
	scissor_rect := [0, 0, target.desc.width, target.desc.height]
	if c.state.scissor.w > 0 && c.state.scissor.h > 0 {
		scissor_rect[0] = c.state.scissor.x
		scissor_rect[1] = c.state.scissor.y
		scissor_rect[2] = c.state.scissor.w
		scissor_rect[3] = c.state.scissor.h
	}
	dx_draw(d3d_state.shim_context, target.dx_texture, target.desc.width, target.desc.height, vertex_buffer, c_dx_immediate_vertex_floats * 4, 0, vertex_count, &ortho.e[0], &white_tint[0], topology, nil, &scissor_rect[0])
	scissor_rect.free()
	white_tint.free()
	dx_discard_buffer(vertex_buffer)
}

// backend_draw_geometry draws `vertex_count` pixel space x,y,r,g,b,a vertices of `vertices` as x,y,z,r,g,b,a.
fn (c &Context) backend_draw_geometry(topology PrimitiveType, vertices []f32, vertex_count int) {
	vertices_with_z := []f32{cap: vertex_count * c_dx_immediate_vertex_floats, @allocator: c.allocator}
	for i := 0; i < vertex_count; i++ {
		first_float :: i * c_geometry_2d_vertex_floats
		vertices_with_z << vertices[first_float]
		vertices_with_z << vertices[first_float + 1]
		vertices_with_z << f32(0.0)
		for component := 2; component < c_geometry_2d_vertex_floats; component++ {
			vertices_with_z << vertices[first_float + component]
		}
	}
	c.dx_draw_immediate(dx_topology(topology), vertices_with_z, vertex_count)
	vertices_with_z.free()
}

// dx_topology returns the `dx_draw` topology of `primitive`: 0 points, 1 lines or 2 triangles.
fn dx_topology(primitive PrimitiveType) int {
	if primitive == .points {
		return 0
	}
	if primitive == .lines {
		return 1
	}
	return 2
}
