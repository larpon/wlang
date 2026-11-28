// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// GL functions come from `backend_gl_egl.w`, `$foreign` OpenGL ES 3 on EGL, or from `backend_gl_cgl.w`, OpenGL 4.1 Core
// on CGL of macOS. GLenum, GLuint and GLbitfield are `u32`, GLint and GLsizei are `int`, GLfloat is `f32`.
$if @os.macos {
	$load './backend_gl_cgl.w'
} $else {
	$load './backend_gl_egl.w'
}

c_gl_texture_2d :: u32(0x0DE1)
c_gl_rgba :: u32(0x1908)
c_gl_unsigned_byte :: u32(0x1401)
c_gl_unsigned_short :: u32(0x1403)
c_gl_float :: u32(0x1406)
c_gl_nearest :: 0x2600
c_gl_linear :: 0x2601
c_gl_clamp_to_edge :: 0x812F
c_gl_repeat :: 0x2901
c_gl_mirrored_repeat :: 0x8370
c_gl_texture_min_filter :: u32(0x2801)
c_gl_texture_mag_filter :: u32(0x2800)
c_gl_texture_wrap_s :: u32(0x2802)
c_gl_texture_wrap_t :: u32(0x2803)
c_gl_framebuffer :: u32(0x8D40)
c_gl_renderbuffer :: u32(0x8D41)
c_gl_color_attachment0 :: u32(0x8CE0)
c_gl_depth_attachment :: u32(0x8D00)
c_gl_depth_component16 :: u32(0x81A5)
c_gl_framebuffer_complete :: u32(0x8CD5)
c_gl_color_buffer_bit :: u32(0x4000)
c_gl_depth_buffer_bit :: u32(0x100)
c_gl_depth_test :: u32(0x0B71)
c_gl_blend :: u32(0x0BE2)
c_gl_scissor_test :: u32(0x0C11)
c_gl_cull_face :: u32(0x0B44)
c_gl_src_alpha :: u32(0x0302)
c_gl_one_minus_src_alpha :: u32(0x0303)
c_gl_one :: u32(1)
c_gl_array_buffer :: u32(0x8892)
c_gl_element_array_buffer :: u32(0x8893)
c_gl_static_draw :: u32(0x88E4)
c_gl_dynamic_draw :: u32(0x88E8)
c_gl_vertex_shader :: u32(0x8B31)
c_gl_fragment_shader :: u32(0x8B30)
c_gl_compile_status :: u32(0x8B81)
c_gl_link_status :: u32(0x8B82)
c_gl_triangles :: u32(0x0004)
c_gl_lines :: u32(0x0001)
c_gl_points :: u32(0x0000)
c_gl_texture0 :: u32(0x84C0)
c_gl_never :: u32(0x0200)
c_gl_less :: u32(0x0201)
c_gl_equal :: u32(0x0202)
c_gl_lequal :: u32(0x0203)
c_gl_greater :: u32(0x0204)
c_gl_notequal :: u32(0x0205)
c_gl_gequal :: u32(0x0206)
c_gl_always :: u32(0x0207)
c_gl_unpack_alignment :: u32(0x0CF5)
c_gl_pack_alignment :: u32(0x0D05)
c_gl_rgba8 :: u32(0x8058)
c_gl_read_framebuffer :: u32(0x8CA8)
c_gl_draw_framebuffer :: u32(0x8CA9)
c_gl_max_samples :: u32(0x8D57)
c_gl_major_version :: u32(0x821B)
c_gl_minor_version :: u32(0x821C)
c_gl_compute_shader :: u32(0x91B9)
c_gl_write_only :: u32(0x88B9)
c_gl_all_barrier_bits :: u32(0xFFFFFFFF)

// GLState is the per `Context` state of the OpenGL backend, OpenGL ES 3 on a headless EGL context, or OpenGL 4.1 Core
// on a CGL context on macOS. Images are textures, render targets have a framebuffer and their GL rows are bottom-up.
struct GLState {
	platform            GLPlatform
	glsl                GLSLDialect
	vertex_array        u32 // bound for all draws, OpenGL Core has no default vertex array
	color_program       u32
	texture_program     u32
	primitive_buffer    u32
	max_samples         int
	has_compute_shaders bool
}

fn backend_kind() Backend {
	return .gl
}

fn (c &Context) gl_state() &GLState {
	return &GLState(c.backend_state)
}

$load './backend_gl_setup.w'
$load './backend_gl_draw.w'
$load './geometry_2d.w'
