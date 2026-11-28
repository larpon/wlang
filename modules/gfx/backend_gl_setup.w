// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

fn (c &Context) backend_setup() ! {
	gl := &GLState{
		@allocator: c.allocator
	}
	gl_platform_setup(gl, c.allocator) or {
		c.allocator.free(gl)
		return err
	}
	c.backend_state = gl
	// tightly packed rgba8 up- and downloads
	gl_pixel_store_i(c_gl_unpack_alignment, 1)
	gl_pixel_store_i(c_gl_pack_alignment, 1)
	gl_major := 0
	gl_minor := 0
	gl_get_integer_v(c_gl_major_version, &gl_major)
	gl_get_integer_v(c_gl_minor_version, &gl_minor)
	// OpenGL ES 3.1 has compute shaders, OpenGL 4.1 Core of macOS and WebGL 2 have none
	$if !@os.macos && !@os.wasm32_emcc {
		gl.has_compute_shaders = gl_major > 3 || (gl_major == 3 && gl_minor >= 1)
	}
	max_samples := 0
	gl_get_integer_v(c_gl_max_samples, &max_samples)
	gl.max_samples = max_samples
	vertex_array := u32(0)
	gl_gen_vertex_arrays(1, &vertex_array)
	gl_bind_vertex_array(vertex_array)
	gl.vertex_array = vertex_array
	gl.color_program = c.gl_build_generated_program(gl_color_vertex_source(gl.glsl, c.allocator), gl_color_fragment_source(gl.glsl, c.allocator)) or {
		return error('gfx: building the gl color program failed: ${err.msg()}'@error)
	}
	gl.texture_program = c.gl_build_generated_program(gl_texture_vertex_source(gl.glsl, c.allocator), gl_texture_fragment_source(gl.glsl, c.allocator)) or {
		return error('gfx: building the gl texture program failed: ${err.msg()}'@error)
	}
	primitive_buffer := u32(0)
	gl_gen_buffers(1, &primitive_buffer)
	gl.primitive_buffer = primitive_buffer
}

fn (c &Context) backend_shutdown() {
	if c.backend_state == nil {
		return
	}
	gl := c.gl_state()
	if gl.primitive_buffer != u32(0) {
		gl_delete_buffers(1, &gl.primitive_buffer)
	}
	if gl.texture_program != u32(0) {
		gl_delete_program(gl.texture_program)
	}
	if gl.color_program != u32(0) {
		gl_delete_program(gl.color_program)
	}
	if gl.vertex_array != u32(0) {
		gl_delete_vertex_arrays(1, &gl.vertex_array)
	}
	gl_platform_shutdown(gl)
	c.allocator.free(gl)
	c.backend_state = nil
}

// backend_make_image creates an immutable rgba8 texture, plus a framebuffer for a render target.
// An MSAA render target renders into multisampled renderbuffers, `backend_end_pass` resolves them.
fn (c &Context) backend_make_image(slot &ImageSlot) ! {
	gl :: c.gl_state()
	if slot.desc.sample_count > gl.max_samples {
		return error('gfx: gl supports at most ${gl.max_samples} samples, got ${slot.desc.sample_count}'@error)
	}
	texture := u32(0)
	gl_gen_textures(1, &texture)
	gl_bind_texture(c_gl_texture_2d, texture)
	$if @os.macos {
		// OpenGL 4.1 has no immutable textures
		gl_tex_image_2d(c_gl_texture_2d, 0, int(c_gl_rgba8), slot.desc.width, slot.desc.height, 0, c_gl_rgba, c_gl_unsigned_byte, nil)
	} $else {
		// immutable storage allows compute image stores
		gl_tex_storage_2d(c_gl_texture_2d, 1, c_gl_rgba8, slot.desc.width, slot.desc.height)
	}
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_min_filter, c_gl_nearest)
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_mag_filter, c_gl_nearest)
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_wrap_s, c_gl_clamp_to_edge)
	gl_tex_parameter_i(c_gl_texture_2d, c_gl_texture_wrap_t, c_gl_clamp_to_edge)
	slot.gl_texture = texture
	if slot.desc.usage == .render_target {
		framebuffer := u32(0)
		gl_gen_framebuffers(1, &framebuffer)
		gl_bind_framebuffer(c_gl_framebuffer, framebuffer)
		gl_framebuffer_texture_2d(c_gl_framebuffer, c_gl_color_attachment0, c_gl_texture_2d, texture, 0)
		slot.gl_framebuffer = framebuffer
		if slot.desc.sample_count > 1 {
			gl_check_framebuffer(slot.gl_framebuffer)!
			msaa_framebuffer := u32(0)
			gl_gen_framebuffers(1, &msaa_framebuffer)
			gl_bind_framebuffer(c_gl_framebuffer, msaa_framebuffer)
			msaa_color := u32(0)
			gl_gen_renderbuffers(1, &msaa_color)
			gl_bind_renderbuffer(c_gl_renderbuffer, msaa_color)
			gl_renderbuffer_storage_multisample(c_gl_renderbuffer, slot.desc.sample_count, c_gl_rgba8, slot.desc.width, slot.desc.height)
			gl_framebuffer_renderbuffer(c_gl_framebuffer, c_gl_color_attachment0, c_gl_renderbuffer, msaa_color)
			slot.gl_msaa_framebuffer = msaa_framebuffer
			slot.gl_msaa_color = msaa_color
		}
		// depth buffer belongs to framebuffer passes rendered onto
		depth_buffer := u32(0)
		gl_gen_renderbuffers(1, &depth_buffer)
		gl_bind_renderbuffer(c_gl_renderbuffer, depth_buffer)
		gl_renderbuffer_storage_multisample(c_gl_renderbuffer, gl_renderbuffer_samples(slot), c_gl_depth_component16, slot.desc.width, slot.desc.height)
		gl_framebuffer_renderbuffer(c_gl_framebuffer, c_gl_depth_attachment, c_gl_renderbuffer, depth_buffer)
		slot.gl_depth_renderbuffer = depth_buffer
		gl_check_framebuffer(gl_pass_framebuffer(slot))!
	}
}

// gl_renderbuffer_samples returns the renderbuffer sample count of `slot`, `0` without MSAA.
fn gl_renderbuffer_samples(slot &ImageSlot) int {
	if slot.desc.sample_count > 1 {
		return slot.desc.sample_count
	}
	return 0
}

fn gl_pass_framebuffer(slot &ImageSlot) u32 {
	if slot.gl_msaa_framebuffer != u32(0) {
		return slot.gl_msaa_framebuffer
	}
	return slot.gl_framebuffer
}

fn gl_check_framebuffer(framebuffer u32) ! {
	gl_bind_framebuffer(c_gl_framebuffer, framebuffer)
	status :: gl_check_framebuffer_status(c_gl_framebuffer)
	gl_bind_framebuffer(c_gl_framebuffer, 0)
	if status != c_gl_framebuffer_complete {
		return error('gfx: gl framebuffer incomplete (status 0x${status.hex()})'@error)
	}
}

fn (c &Context) backend_discard_image(slot &ImageSlot) {
	if slot.gl_msaa_framebuffer != u32(0) {
		gl_delete_framebuffers(1, &slot.gl_msaa_framebuffer)
		slot.gl_msaa_framebuffer = u32(0)
	}
	if slot.gl_msaa_color != u32(0) {
		gl_delete_renderbuffers(1, &slot.gl_msaa_color)
		slot.gl_msaa_color = u32(0)
	}
	if slot.gl_framebuffer != u32(0) {
		gl_delete_framebuffers(1, &slot.gl_framebuffer)
		slot.gl_framebuffer = u32(0)
	}
	if slot.gl_depth_renderbuffer != u32(0) {
		gl_delete_renderbuffers(1, &slot.gl_depth_renderbuffer)
		slot.gl_depth_renderbuffer = u32(0)
	}
	if slot.gl_texture != u32(0) {
		gl_delete_textures(1, &slot.gl_texture)
		slot.gl_texture = u32(0)
	}
}

// backend_update_image uploads top-down rgba8 `pixels` into the texture, row by row.
fn (c &Context) backend_update_image(slot &ImageSlot, pixels []u8) ! {
	gl_bind_texture(c_gl_texture_2d, slot.gl_texture)
	if !gl_is_bottom_up(slot) {
		gl_tex_sub_image_2d(c_gl_texture_2d, 0, 0, 0, slot.desc.width, slot.desc.height, c_gl_rgba, c_gl_unsigned_byte, pixels.data)
		return
	}
	row_bytes :: slot.desc.width * 4
	for row := 0; row < slot.desc.height; row++ {
		gl_tex_sub_image_2d(c_gl_texture_2d, 0, 0, slot.desc.height - 1 - row, slot.desc.width, 1, c_gl_rgba, c_gl_unsigned_byte, &u8(pixels.data) + (row * row_bytes))
	}
}

// gl_is_bottom_up returns `true` if GL rows of `slot` are bottom-up.
fn gl_is_bottom_up(slot &ImageSlot) bool {
	return slot.gl_framebuffer != u32(0)
}

fn (c &Context) backend_begin_pass(slot &ImageSlot, pass Pass) {
	gl_bind_framebuffer(c_gl_framebuffer, gl_pass_framebuffer(slot))
	gl_viewport(0, 0, slot.desc.width, slot.desc.height)
	gl_disable(c_gl_scissor_test)
	gl_disable(c_gl_cull_face)
	if pass.load == .clear {
		clear_color :: pass.clear_color
		gl_clear_color(f32(clear_color.r) / 255.0, f32(clear_color.g) / 255.0, f32(clear_color.b) / 255.0, f32(clear_color.a) / 255.0)
		gl_depth_mask(u8(1))
		gl_clear(c_gl_color_buffer_bit | c_gl_depth_buffer_bit)
	}
}

fn (c &Context) backend_end_pass() {
	slot :: c.image_slot(c.pass_target) or { return }
	if slot.gl_msaa_framebuffer != u32(0) {
		// scissor test also clips blits
		gl_disable(c_gl_scissor_test)
		gl_bind_framebuffer(c_gl_read_framebuffer, slot.gl_msaa_framebuffer)
		gl_bind_framebuffer(c_gl_draw_framebuffer, slot.gl_framebuffer)
		width :: slot.desc.width
		height :: slot.desc.height
		gl_blit_framebuffer(0, 0, width, height, 0, 0, width, height, c_gl_color_buffer_bit, u32(c_gl_nearest))
		gl_bind_framebuffer(c_gl_framebuffer, 0)
	}
	gl_finish()
}

fn (c &Context) backend_commit() {
	gl_finish()
}

fn (c &Context) backend_read_pixels(slot &ImageSlot, dst []u8) ! {
	c.backend_read_region(slot, 0, 0, slot.desc.width, slot.desc.height, dst)!
}

// backend_read_region reads the `width` x `height` region at `x`,`y` back into `dst`.
fn (c &Context) backend_read_region(slot &ImageSlot, x int, y int, width int, height int, dst []u8) ! {
	if !gl_is_bottom_up(slot) {
		// other images have no framebuffer
		read_framebuffer := u32(0)
		gl_gen_framebuffers(1, &read_framebuffer)
		gl_bind_framebuffer(c_gl_framebuffer, read_framebuffer)
		gl_framebuffer_texture_2d(c_gl_framebuffer, c_gl_color_attachment0, c_gl_texture_2d, slot.gl_texture, 0)
		gl_read_pixels(x, y, width, height, c_gl_rgba, c_gl_unsigned_byte, dst.data)
		gl_bind_framebuffer(c_gl_framebuffer, 0)
		gl_delete_framebuffers(1, &read_framebuffer)
		return
	}
	gl_bind_framebuffer(c_gl_framebuffer, slot.gl_framebuffer)
	bottom_up_y :: slot.desc.height - (y + height)
	bottom_up_pixels := []u8{len: width * height * 4, @allocator: c.allocator}
	gl_read_pixels(x, bottom_up_y, width, height, c_gl_rgba, c_gl_unsigned_byte, bottom_up_pixels.data)
	row_bytes :: width * 4
	for row := 0; row < height; row++ {
		src_offset :: (height - 1 - row) * row_bytes
		mem.memcpy(&u8(dst.data) + (row * row_bytes), &u8(bottom_up_pixels.data) + src_offset, isize(row_bytes))
	}
	bottom_up_pixels.free()
}

fn (c &Context) backend_make_buffer(slot &BufferSlot) ! {
	buffer := u32(0)
	gl_gen_buffers(1, &buffer)
	target :: gl_buffer_target(slot.desc.usage)
	gl_bind_buffer(target, buffer)
	gl_buffer_data(target, isize(slot.desc.size), slot.desc.data, c_gl_dynamic_draw)
	slot.gl_buffer = buffer
}

fn (c &Context) backend_update_buffer(slot &BufferSlot, data &void, size int) {
	target :: gl_buffer_target(slot.desc.usage)
	gl_bind_buffer(target, slot.gl_buffer)
	gl_buffer_sub_data(target, isize(0), isize(size), data)
}

fn (c &Context) backend_discard_buffer(slot &BufferSlot) {
	if slot.gl_buffer != u32(0) {
		gl_delete_buffers(1, &slot.gl_buffer)
		slot.gl_buffer = u32(0)
	}
}

fn gl_buffer_target(usage BufferUsage) u32 {
	if usage == .index {
		return c_gl_element_array_buffer
	}
	return c_gl_array_buffer
}

// backend_make_shader compiles WSL source of shader and links a GLSL program for a fragment shader.
// `backend_dispatch` links compute programs.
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
		gl :: c.gl_state()
		slot.gl_program = c.gl_build_generated_program(gl_texture_vertex_source(gl.glsl, c.allocator), shader_to_glsl_fragment(&program, gl.glsl, c.allocator)) or {
			return error('gfx: translating the shader to GLSL failed: ${err.msg()}'@error)
		}
	}
}

fn (c &Context) backend_discard_shader(slot &ShaderSlot) {
	if slot.gl_program != u32(0) {
		gl_delete_program(slot.gl_program)
		slot.gl_program = u32(0)
	}
	if slot.program.valid {
		program_free(&slot.program)
		slot.program.valid = false
	}
}

// gl_build_generated_program links a program of `vertex_source` and `fragment_source` and frees both sources.
fn (c &Context) gl_build_generated_program(vertex_source string, fragment_source string) !u32 {
	defer {
		c.allocator.free(vertex_source.str)
		c.allocator.free(fragment_source.str)
	}
	return gl_build_program(vertex_source, fragment_source)
}

fn gl_build_program(vertex_source string, fragment_source string) !u32 {
	vertex_shader :: gl_compile_stage(c_gl_vertex_shader, vertex_source)!
	fragment_shader :: gl_compile_stage(c_gl_fragment_shader, fragment_source) or {
		gl_delete_shader(vertex_shader)
		return err
	}
	program :: gl_create_program()
	gl_attach_shader(program, vertex_shader)
	gl_attach_shader(program, fragment_shader)
	gl_link_program(program)
	gl_delete_shader(vertex_shader)
	gl_delete_shader(fragment_shader)
	is_linked := 0
	gl_get_program_iv(program, c_gl_link_status, &is_linked)
	if is_linked == 0 {
		gl_delete_program(program)
		return error('gl program link failed')
	}
	return program
}

fn gl_build_compute_program(compute_source string) !u32 {
	compute_shader :: gl_compile_stage(c_gl_compute_shader, compute_source)!
	program :: gl_create_program()
	gl_attach_shader(program, compute_shader)
	gl_link_program(program)
	gl_delete_shader(compute_shader)
	is_linked := 0
	gl_get_program_iv(program, c_gl_link_status, &is_linked)
	if is_linked == 0 {
		gl_delete_program(program)
		return error('gl compute program link failed')
	}
	return program
}

fn gl_compile_stage(stage u32, source string) !u32 {
	shader :: gl_create_shader(stage)
	source_cstr :: &char(source.str)
	gl_shader_source(shader, 1, &source_cstr, nil)
	gl_compile_shader(shader)
	is_compiled := 0
	gl_get_shader_iv(shader, c_gl_compile_status, &is_compiled)
	if is_compiled == 0 {
		info_log := [512]u8{}
		info_log_len := 0
		gl_get_shader_info_log(shader, 512, &info_log_len, &char(&info_log[0]))
		info_log_text :: string{
			str: &u8(&info_log[0])
			len: u32(info_log_len)
		}
		gl_delete_shader(shader)
		return error('gl shader compile failed: ${info_log_text}'@error)
	}
	return shader
}
