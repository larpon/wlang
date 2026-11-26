// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

fn (c &Context) backend_setup() ! {
	gl := &GLState{
		@allocator: c.allocator
	}
	egl_major := 0
	egl_minor := 0
	display := egl_get_display(c_egl_default_display)
	if display == nil || egl_initialize(display, &egl_major, &egl_minor) == u32(0) {
		// default display of Wayland or X11 session needs a native connection - others do not
		$if !@os.android {
			display = egl_get_platform_display(c_egl_platform_surfaceless, c_egl_default_display, nil)
		}
		if display == nil || egl_initialize(display, &egl_major, &egl_minor) == u32(0) {
			c.allocator.free(gl)
			return error('gfx: eglInitialize failed (egl error ${egl_get_error()})'@error)
		}
	}
	egl_bind_api(c_egl_opengl_es_api)
	// Android window surfaces use the context config apparently...
	surface_bits :: $if @os.android { c_egl_pbuffer_bit | c_egl_window_bit } $else { c_egl_pbuffer_bit }
	config_attrs := [15]int{
		c_egl_surface_type,
		surface_bits,
		c_egl_renderable_type,
		c_egl_opengl_es3_bit,
		c_egl_red_size,
		8,
		c_egl_green_size,
		8,
		c_egl_blue_size,
		8,
		c_egl_alpha_size,
		8,
		c_egl_depth_size,
		16,
		c_egl_none,
	}
	config := &void(0)
	config_count := 0
	if egl_choose_config(display, &config_attrs[0], &config, 1, &config_count) == u32(0) || config_count < 1 {
		egl_terminate(display)
		c.allocator.free(gl)
		return error('gfx: eglChooseConfig found no RGBA8 pbuffer config'@error)
	}
	pbuffer_attrs := [5]int{c_egl_width, 16, c_egl_height, 16, c_egl_none}
	surface :: egl_create_pbuffer_surface(display, config, &pbuffer_attrs[0])
	context_attrs := [3]int{c_egl_context_client_version, 3, c_egl_none}
	egl_context :: egl_create_context(display, config, c_egl_no_context, &context_attrs[0])
	if egl_context == nil {
		egl_terminate(display)
		c.allocator.free(gl)
		return error('gfx: eglCreateContext failed (egl error ${egl_get_error()})'@error)
	}
	if egl_make_current(display, surface, surface, egl_context) == u32(0) {
		egl_destroy_context(display, egl_context)
		egl_terminate(display)
		c.allocator.free(gl)
		return error('gfx: eglMakeCurrent failed (egl error ${egl_get_error()})'@error)
	}
	gl.egl_display = display
	gl.egl_context = egl_context
	gl.egl_config = config
	gl.egl_surface = surface
	c.backend_state = gl
	// tightly packed rgba8 up- and downloads
	gl_pixel_store_i(c_gl_unpack_alignment, 1)
	gl_pixel_store_i(c_gl_pack_alignment, 1)
	gl_major := 0
	gl_minor := 0
	gl_get_integer_v(c_gl_major_version, &gl_major)
	gl_get_integer_v(c_gl_minor_version, &gl_minor)
	gl.has_compute_shaders = gl_major > 3 || (gl_major == 3 && gl_minor >= 1)
	max_samples := 0
	gl_get_integer_v(c_gl_max_samples, &max_samples)
	gl.max_samples = max_samples
	gl.color_program = gl_build_program(gl_color_vertex_source(), gl_color_fragment_source()) or {
		return error('gfx: building the gl color program failed: ${err.msg()}'@error)
	}
	gl.texture_program = gl_build_program(gl_texture_vertex_source(), gl_texture_fragment_source()) or {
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
	if gl.egl_display != nil {
		egl_make_current(gl.egl_display, nil, nil, nil)
		if gl.egl_context != nil {
			egl_destroy_context(gl.egl_display, gl.egl_context)
		}
		if gl.egl_surface != nil {
			egl_destroy_surface(gl.egl_display, gl.egl_surface)
		}
		egl_terminate(gl.egl_display)
	}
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
	// immutable storage allows compute image stores
	gl_tex_storage_2d(c_gl_texture_2d, 1, c_gl_rgba8, slot.desc.width, slot.desc.height)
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
	if program.kind == .compute && !c.gl_state().has_compute_shaders {
		return error('gfx: compute shaders need GL ES 3.1'@error)
	}
	if program.kind == .fragment {
		glsl :: shader_to_glsl_fragment(&program, c.allocator)
		slot.gl_program = gl_build_program(gl_texture_vertex_source(), glsl) or {
			c.allocator.free(glsl.str)
			return error('gfx: translating the shader to GLSL failed: ${err.msg()}'@error)
		}
		c.allocator.free(glsl.str)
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
