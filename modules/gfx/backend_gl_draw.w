// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

// gl_color_vertex_source returns the vertex color vertex shader in `dialect`, it maps the 0 to 1 depth of `u_mvp` onto
// the -1 to 1 depth of GL clip space.
fn gl_color_vertex_source(dialect GLSLDialect, allocator mem.Allocator) string {
	return '${dialect.version}${dialect.vertex_input} vec4 a_pos;
${dialect.vertex_input} vec4 a_color;
uniform mat4 u_mvp;
${dialect.vertex_output} vec4 v_color;
void main() {
	v_color = a_color;
	gl_Position = u_mvp * a_pos;
	gl_Position.z = (2.0 * gl_Position.z) - gl_Position.w;
	gl_PointSize = 1.0;
}
'@(allocator)
}

fn gl_color_fragment_source(dialect GLSLDialect, allocator mem.Allocator) string {
	return '${dialect.version}${dialect.fragment_precision}${dialect.fragment_input} vec4 v_color;
uniform vec4 u_tint;
${dialect.fragment_output}void main() {
	${dialect.fragment_color} = v_color * u_tint;
}
'@(allocator)
}

// gl_texture_vertex_source returns the textured vertex shader in `dialect`, `u_uv_flip` is `1.0` for a render target
// texture, its GL rows are bottom-up.
fn gl_texture_vertex_source(dialect GLSLDialect, allocator mem.Allocator) string {
	return '${dialect.version}${dialect.vertex_input} vec4 a_pos;
${dialect.vertex_input} vec4 a_color;
${dialect.vertex_input} vec2 a_uv;
uniform mat4 u_mvp;
uniform float u_uv_flip;
${dialect.vertex_output} vec4 v_color;
${dialect.vertex_output} vec2 v_uv;
void main() {
	v_color = a_color;
	v_uv = vec2(a_uv.x, mix(a_uv.y, 1.0 - a_uv.y, u_uv_flip));
	gl_Position = u_mvp * a_pos;
	gl_Position.z = (2.0 * gl_Position.z) - gl_Position.w;
	gl_PointSize = 1.0;
}
'@(allocator)
}

fn gl_texture_fragment_source(dialect GLSLDialect, allocator mem.Allocator) string {
	return '${dialect.version}${dialect.fragment_precision}${dialect.fragment_input} vec4 v_color;
${dialect.fragment_input} vec2 v_uv;
uniform vec4 u_tint;
uniform sampler2D u_tex;
${dialect.fragment_output}void main() {
	${dialect.fragment_color} = ${dialect.texture_fn}(u_tex, v_uv) * v_color * u_tint;
}
'@(allocator)
}

// gl_fullscreen_vertex_source returns the vertex shader of a compute fragment pass in `dialect`, `a_pos` is in clip
// space.
fn gl_fullscreen_vertex_source(dialect GLSLDialect, allocator mem.Allocator) string {
	return '${dialect.version}${dialect.vertex_input} vec2 a_pos;
void main() {
	gl_Position = vec4(a_pos, 0.0, 1.0);
}
'@(allocator)
}

// gl_custom_program returns the translated GL program of the shader of `pipeline`, or `0`.
fn (c &Context) gl_custom_program(pipeline &PipelineSlot) u32 {
	slot :: c.shader_slot(pipeline.shader) or { return u32(0) }
	return slot.gl_program
}

fn (c &Context) gl_applied_image() &ImageSlot {
	slot :: c.image_slot(c.applied_image) or { return nil }
	return slot
}

fn (c &Context) gl_applied_index_buffer() &BufferSlot {
	slot :: c.buffer_slot(c.applied_index_buffer) or { return nil }
	return slot
}

fn (c &Context) backend_draw(base int, count int) {
	gl :: c.gl_state()
	pipeline := c.pipeline_slot(c.applied_pipeline) or { return }
	vertex_buffer :: c.buffer_slot(c.applied_vertex_buffer) or { return }
	image :: c.gl_applied_image()
	is_textured := pipeline.uv_offset >= 0 && image != nil
	custom_program :: c.gl_custom_program(pipeline)
	program :: if custom_program != u32(0) {
		custom_program
	} else if is_textured {
		gl.texture_program
	} else {
		gl.color_program
	}
	gl_use_program(program)
	c.gl_apply_state(pipeline)
	mvp := c.uniforms.mvp
	gl_uniform_matrix4fv(gl_uniform_location(program, 'u_mvp'), 1, u8(0), &mvp.e[0])
	tint :: c.uniforms.tint
	gl_uniform4f(gl_uniform_location(program, 'u_tint'), f32(tint.r) / 255.0, f32(tint.g) / 255.0, f32(tint.b) / 255.0, f32(tint.a) / 255.0)
	if is_textured {
		gl_active_texture(c_gl_texture0)
		gl_bind_texture(c_gl_texture_2d, image.gl_texture)
		c.gl_apply_sampler()
		gl_uniform1i(gl_uniform_location(program, 'u_tex'), 0)
		uv_flip :: if gl_is_bottom_up(image) { f32(1.0) } else { f32(0.0) }
		gl_uniform1f(gl_uniform_location(program, 'u_uv_flip'), uv_flip)
	}
	gl_bind_buffer(c_gl_array_buffer, vertex_buffer.gl_buffer)
	gl_enable_attribs(program, pipeline, is_textured)
	primitive_mode :: gl_primitive_mode(pipeline.primitive)
	index_buffer :: c.gl_applied_index_buffer()
	if index_buffer != nil {
		index_bytes :: 2
		gl_bind_buffer(c_gl_element_array_buffer, index_buffer.gl_buffer)
		gl_draw_elements(primitive_mode, count, c_gl_unsigned_short, &void(usize(base * index_bytes)))
	} else {
		gl_draw_arrays(primitive_mode, base, count)
	}
	gl_disable_attribs(program, is_textured)
}

// gl_apply_viewport maps clip space onto the top-down pixel rectangle `viewport`.
// NOTE: zero size maps to whole target
fn (c &Context) gl_apply_viewport(viewport Rect) {
	target_height :: c.gl_target_height()
	if viewport.w > 0 && viewport.h > 0 {
		gl_viewport(viewport.x, target_height - (viewport.y + viewport.h), viewport.w, viewport.h)
		return
	}
	slot :: c.image_slot(c.pass_target) or { return }
	gl_viewport(0, 0, slot.desc.width, slot.desc.height)
}

fn gl_enable_attribs(program u32, pipeline &PipelineSlot, is_textured bool) {
	position_location :: gl_get_attrib_location(program, &char('a_pos'.str))
	if position_location >= 0 {
		gl_enable_vertex_attrib_array(u32(position_location))
		gl_vertex_attrib_pointer(u32(position_location), gl_position_components(pipeline.position_format), c_gl_float, u8(0), pipeline.stride, &void(usize(pipeline.position_offset)))
	}
	color_location :: gl_get_attrib_location(program, &char('a_color'.str))
	if color_location >= 0 {
		if pipeline.color_offset >= 0 {
			is_ubyte4n :: pipeline.color_format == .ubyte4n
			normalized :: if is_ubyte4n { u8(1) } else { u8(0) }
			color_type :: if is_ubyte4n { c_gl_unsigned_byte } else { c_gl_float }
			gl_enable_vertex_attrib_array(u32(color_location))
			gl_vertex_attrib_pointer(u32(color_location), 4, color_type, normalized, pipeline.stride, &void(usize(pipeline.color_offset)))
		} else {
			gl_disable_vertex_attrib_array(u32(color_location))
			gl_vertex_attrib4f(u32(color_location), 1.0, 1.0, 1.0, 1.0)
		}
	}
	if is_textured {
		uv_location :: gl_get_attrib_location(program, &char('a_uv'.str))
		if uv_location >= 0 && pipeline.uv_offset >= 0 {
			gl_enable_vertex_attrib_array(u32(uv_location))
			gl_vertex_attrib_pointer(u32(uv_location), 2, c_gl_float, u8(0), pipeline.stride, &void(usize(pipeline.uv_offset)))
		}
	}
}

fn gl_disable_attribs(program u32, is_textured bool) {
	position_location :: gl_get_attrib_location(program, &char('a_pos'.str))
	if position_location >= 0 {
		gl_disable_vertex_attrib_array(u32(position_location))
	}
	color_location :: gl_get_attrib_location(program, &char('a_color'.str))
	if color_location >= 0 {
		gl_disable_vertex_attrib_array(u32(color_location))
	}
	if is_textured {
		uv_location :: gl_get_attrib_location(program, &char('a_uv'.str))
		if uv_location >= 0 {
			gl_disable_vertex_attrib_array(u32(uv_location))
		}
	}
}

fn (c &Context) gl_apply_state(pipeline &PipelineSlot) {
	if pipeline.depth_compare == .always && !pipeline.depth_write {
		gl_disable(c_gl_depth_test)
	} else {
		gl_enable(c_gl_depth_test)
		gl_depth_func(gl_compare_func(pipeline.depth_compare))
	}
	gl_depth_mask(if pipeline.depth_write { u8(1) } else { u8(0) })
	gl_enable(c_gl_blend)
	gl_blend_func_separate(c_gl_src_alpha, c_gl_one_minus_src_alpha, c_gl_one, c_gl_one_minus_src_alpha)
	c.gl_apply_viewport(c.state.viewport)
	gl_apply_scissor(c.state.scissor, c.gl_target_height())
}

fn gl_apply_scissor(scissor Rect, target_height int) {
	if scissor.w > 0 && scissor.h > 0 {
		gl_enable(c_gl_scissor_test)
		gl_scissor(scissor.x, target_height - (scissor.y + scissor.h), scissor.w, scissor.h)
	} else {
		gl_disable(c_gl_scissor_test)
	}
}

fn (c &Context) gl_target_height() int {
	slot :: c.image_slot(c.pass_target) or { return 0 }
	return slot.desc.height
}

fn (c &Context) gl_applied_sampler() &SamplerSlot {
	slot :: c.sampler_slot(c.applied_sampler) or { return nil }
	return slot
}

fn (c &Context) gl_apply_sampler() {
	sampler_desc := SamplerDesc{}
	sampler_slot :: c.gl_applied_sampler()
	if sampler_slot != nil {
		sampler_desc = sampler_slot.desc
	}
	filter :: if sampler_desc.mag_filter == .linear { c_gl_linear } else { c_gl_nearest }
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_min_filter, filter)
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_mag_filter, filter)
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_wrap_s, gl_wrap_mode(sampler_desc.wrap_u))
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_wrap_t, gl_wrap_mode(sampler_desc.wrap_v))
}

fn gl_wrap_mode(wrap Wrap) int {
	if wrap == .clamp_to_edge {
		return c_gl_clamp_to_edge
	}
	if wrap == .mirrored_repeat {
		return c_gl_mirrored_repeat
	}
	return c_gl_repeat
}

fn gl_compare_func(compare CompareFunc) u32 {
	return match compare {
		.always { c_gl_always }
		.never { c_gl_never }
		.less { c_gl_less }
		.less_equal { c_gl_lequal }
		.greater { c_gl_greater }
		.greater_equal { c_gl_gequal }
		.equal { c_gl_equal }
		.not_equal { c_gl_notequal }
	}
}

fn gl_primitive_mode(primitive PrimitiveType) u32 {
	if primitive == .lines {
		return c_gl_lines
	}
	if primitive == .points {
		return c_gl_points
	}
	return c_gl_triangles
}

fn gl_position_components(format VertexFormat) int {
	if format == .float2 {
		return 2
	}
	if format == .float3 {
		return 3
	}
	return 4
}

fn gl_uniform_location(program u32, name string) int {
	return gl_get_uniform_location(program, &char(name.str))
}

// backend_discard_pipeline does nothing, GL programs belong to shaders.
fn (c &Context) backend_discard_pipeline(slot &PipelineSlot) {}

// backend_dispatch runs compute shader `shader` for all pixels of `slot`, as a compute program if the context has
// compute shaders, else as a fragment pass over the image.
fn (c &Context) backend_dispatch(shader &ShaderProgram, slot &ImageSlot) ! {
	$if !@os.macos && !@os.wasm32_emcc {
		if c.gl_state().has_compute_shaders {
			c.gl_dispatch_compute_program(shader, slot)!
			return
		}
	}
	c.gl_dispatch_fragment_pass(shader, slot)!
}

// OpenGL 4.1 Core of macOS and WebGL 2 have no compute shaders and no image stores
$if !@os.macos && !@os.wasm32_emcc {
	fn (c &Context) gl_dispatch_compute_program(shader &ShaderProgram, slot &ImageSlot) ! {
		glsl :: shader_to_glsl_compute(shader, c.allocator)
		if glsl == '' {
			return error('gfx: gl could not translate the compute shader to GLSL'@error)
		}
		compute_program :: gl_build_compute_program(glsl) or {
			c.allocator.free(glsl.str)
			return error('gfx: gl compute shader build failed: ${err.msg()}'@error)
		}
		c.allocator.free(glsl.str)
		gl_use_program(compute_program)
		gl_bind_image_texture(u32(0), slot.gl_texture, 0, u8(0), 0, c_gl_write_only, c_gl_rgba8)
		is_bottom_up :: if gl_is_bottom_up(slot) { 1 } else { 0 }
		gl_uniform1i(gl_uniform_location(compute_program, 'u_is_bottom_up'), is_bottom_up)
		gl_dispatch_compute(u32(slot.desc.width), u32(slot.desc.height), u32(1))
		gl_memory_barrier(c_gl_all_barrier_bits)
		gl_delete_program(compute_program)
	}
}

// gl_dispatch_fragment_pass computes `shader` for all pixels of `slot` with a fragment shader over one triangle
// covering the image, writing the result without blending.
fn (c &Context) gl_dispatch_fragment_pass(shader &ShaderProgram, slot &ImageSlot) ! {
	gl :: c.gl_state()
	program :: c.gl_build_generated_program(gl_fullscreen_vertex_source(gl.glsl, c.allocator), shader_to_glsl_compute_fragment(shader, gl.glsl, c.allocator)) or {
		return error('gfx: gl compute fragment shader build failed: ${err.msg()}'@error)
	}

	// a dynamic image has no framebuffer, its GL rows are top-down
	framebuffer := slot.gl_framebuffer
	if framebuffer == u32(0) {
		gl_gen_framebuffers(1, &framebuffer)
		gl_bind_framebuffer(c_gl_framebuffer, framebuffer)
		gl_framebuffer_texture_2d(c_gl_framebuffer, c_gl_color_attachment0, c_gl_texture_2d, slot.gl_texture, 0)
	}
	gl_bind_framebuffer(c_gl_framebuffer, framebuffer)
	gl_viewport(0, 0, slot.desc.width, slot.desc.height)
	gl_disable(c_gl_scissor_test)
	gl_disable(c_gl_depth_test)
	gl_disable(c_gl_blend)
	gl_use_program(program)
	gl_uniform2f(gl_uniform_location(program, 'u_dims'), f32(slot.desc.width), f32(slot.desc.height))
	is_bottom_up :: if gl_is_bottom_up(slot) { 1 } else { 0 }
	gl_uniform1i(gl_uniform_location(program, 'u_is_bottom_up'), is_bottom_up)
	// one triangle covers the clip space square
	triangle := [6]f32{-1.0, -1.0, 3.0, -1.0, -1.0, 3.0}
	gl_bind_buffer(c_gl_array_buffer, gl.primitive_buffer)
	gl_buffer_data(c_gl_array_buffer, isize(6 * 4), &triangle[0], c_gl_dynamic_draw)
	position_location :: gl_get_attrib_location(program, &char('a_pos'.str))
	gl_enable_vertex_attrib_array(u32(position_location))
	gl_vertex_attrib_pointer(u32(position_location), 2, c_gl_float, u8(0), 2 * 4, &void(usize(0)))
	gl_draw_arrays(c_gl_triangles, 0, 3)
	gl_disable_vertex_attrib_array(u32(position_location))
	gl_bind_framebuffer(c_gl_framebuffer, 0)
	if framebuffer != slot.gl_framebuffer {
		gl_delete_framebuffers(1, &framebuffer)
	}
	gl_delete_program(program)
	gl_finish()
}

fn (c &Context) backend_draw_geometry(topology PrimitiveType, vertices []f32, vertex_count int) {
	gl :: c.gl_state()
	slot :: c.image_slot(c.pass_target) or { return }
	gl_use_program(gl.color_program)
	gl_disable(c_gl_depth_test)
	gl_depth_mask(u8(0))
	gl_enable(c_gl_blend)
	gl_blend_func_separate(c_gl_src_alpha, c_gl_one_minus_src_alpha, c_gl_one, c_gl_one_minus_src_alpha)
	gl_apply_scissor(c.state.scissor, slot.desc.height)
	c.gl_apply_viewport(Rect{})
	ortho := gl_pixel_ortho(slot.desc.width, slot.desc.height)
	gl_uniform_matrix4fv(gl_uniform_location(gl.color_program, 'u_mvp'), 1, u8(0), &ortho.e[0])
	gl_uniform4f(gl_uniform_location(gl.color_program, 'u_tint'), 1.0, 1.0, 1.0, 1.0)
	vertex_stride :: 6 * 4
	color_offset :: 2 * 4
	gl_bind_buffer(c_gl_array_buffer, gl.primitive_buffer)
	gl_buffer_data(c_gl_array_buffer, isize(vertex_count * vertex_stride), vertices.data, c_gl_dynamic_draw)
	position_location :: gl_get_attrib_location(gl.color_program, &char('a_pos'.str))
	color_location :: gl_get_attrib_location(gl.color_program, &char('a_color'.str))
	gl_enable_vertex_attrib_array(u32(position_location))
	gl_vertex_attrib_pointer(u32(position_location), 2, c_gl_float, u8(0), vertex_stride, &void(usize(0)))
	gl_enable_vertex_attrib_array(u32(color_location))
	gl_vertex_attrib_pointer(u32(color_location), 4, c_gl_float, u8(0), vertex_stride, &void(usize(color_offset)))
	gl_draw_arrays(gl_primitive_mode(topology), 0, vertex_count)
	gl_disable_vertex_attrib_array(u32(position_location))
	gl_disable_vertex_attrib_array(u32(color_location))
}

fn gl_pixel_ortho(width int, height int) Mat4 {
	ortho := mat4_identity()
	ortho.e[0] = 2.0 / f32(width)
	ortho.e[5] = -2.0 / f32(height)
	ortho.e[12] = -1.0
	ortho.e[13] = 1.0
	return ortho
}
