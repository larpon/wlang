// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

libegl :: $system_library 'libEGL'
libgles :: $system_library 'libGLESv2'

$c libegl {
	#include <EGL/egl.h>
	$flag .ld -lEGL
}
$c libgles {
	#include <GLES3/gl3.h>
	$flag .ld -lGLESv2
}

$if @os.wasm32_emcc {
	// OpenGL ES 3 is WebGL 2 in a browser
	$c libgles {
		$flag .ld -sMIN_WEBGL_VERSION=2
		$flag .ld -sMAX_WEBGL_VERSION=2
	}

	libgl_emscripten :: $system_library 'emscripten'

	$c libgl_emscripten {
		#include "@code.dir/backend_gl_emscripten_shim.h"
		$flag .c @code.dir/backend_gl_emscripten_shim.c
	}

	fn w_gfx_em_gl_canvas_init() int $foreign libgl_emscripten
	// egl_create_canvas_surface returns the surface of `Module.canvas`, `EGLNativeWindowType` is an `int` and unused
	fn egl_create_canvas_surface(display &void, config &void, native_window int, attributes &int) &void $foreign libegl 'eglCreateWindowSurface'
}

// EGL handles are opaque pointers, EGLint is `int`, EGLenum and EGLBoolean are `u32`.
fn egl_get_display(display_id &void) &void $foreign libegl 'eglGetDisplay'
fn egl_get_proc_address(name &char) &void $foreign libegl 'eglGetProcAddress'
fn egl_initialize(display &void, major &int, minor &int) u32 $foreign libegl 'eglInitialize'
fn egl_terminate(display &void) u32 $foreign libegl 'eglTerminate'
fn egl_bind_api(api u32) u32 $foreign libegl 'eglBindAPI'
fn egl_choose_config(display &void, attributes &int, configs &&void, config_size int, config_count &int) u32 $foreign libegl 'eglChooseConfig'
fn egl_create_pbuffer_surface(display &void, config &void, attributes &int) &void $foreign libegl 'eglCreatePbufferSurface'
fn egl_create_context(display &void, config &void, share_context &void, attributes &int) &void $foreign libegl 'eglCreateContext'
fn egl_make_current(display &void, draw &void, read &void, egl_context &void) u32 $foreign libegl 'eglMakeCurrent'
fn egl_destroy_context(display &void, egl_context &void) u32 $foreign libegl 'eglDestroyContext'
fn egl_destroy_surface(display &void, surface &void) u32 $foreign libegl 'eglDestroySurface'
fn egl_get_error() int $foreign libegl 'eglGetError'
fn egl_get_config_attrib(display &void, config &void, attribute int, value &int) u32 $foreign libegl 'eglGetConfigAttrib'
fn egl_create_window_surface(display &void, config &void, native_window &void, attributes &int) &void $foreign libegl 'eglCreateWindowSurface'
fn egl_swap_buffers(display &void, surface &void) u32 $foreign libegl 'eglSwapBuffers'
fn egl_swap_interval(display &void, interval int) u32 $foreign libegl 'eglSwapInterval'

c_egl_default_display :: &void(0)
c_egl_no_context :: &void(0)
c_egl_pbuffer_bit :: 1
c_egl_window_bit :: 4
c_egl_native_visual_id :: 0x302E
c_egl_opengl_es_api :: u32(0x30A0)
c_egl_opengl_es3_bit :: 0x40
c_egl_none :: 0x3038
c_egl_surface_type :: 0x3033
c_egl_renderable_type :: 0x3040
c_egl_red_size :: 0x3024
c_egl_green_size :: 0x3023
c_egl_blue_size :: 0x3022
c_egl_alpha_size :: 0x3021
c_egl_depth_size :: 0x3025
c_egl_width :: 0x3057
c_egl_height :: 0x3056
c_egl_context_client_version :: 0x3098
c_egl_platform_surfaceless :: u32(0x31DD) // EGL_PLATFORM_SURFACELESS_MESA

// GLenum, GLuint and GLbitfield are `u32`, GLint and GLsizei are `int`, GLfloat is `f32`.
fn gl_gen_textures(count int, ids &u32) $foreign libgles 'glGenTextures'
fn gl_bind_texture(target u32, texture u32) $foreign libgles 'glBindTexture'
fn gl_tex_image_2d(target u32, level int, internal_format int, width int, height int, border int, format u32, type u32, pixels &void) $foreign libgles 'glTexImage2D'
fn gl_tex_parameter_i(target u32, pname u32, param int) $foreign libgles 'glTexParameteri'
fn gl_delete_textures(count int, textures &u32) $foreign libgles 'glDeleteTextures'
fn gl_gen_framebuffers(count int, ids &u32) $foreign libgles 'glGenFramebuffers'
fn gl_bind_framebuffer(target u32, framebuffer u32) $foreign libgles 'glBindFramebuffer'
fn gl_framebuffer_texture_2d(target u32, attachment u32, texture_target u32, texture u32, level int) $foreign libgles 'glFramebufferTexture2D'
fn gl_delete_framebuffers(count int, framebuffers &u32) $foreign libgles 'glDeleteFramebuffers'
fn gl_gen_renderbuffers(count int, ids &u32) $foreign libgles 'glGenRenderbuffers'
fn gl_bind_renderbuffer(target u32, renderbuffer u32) $foreign libgles 'glBindRenderbuffer'
fn gl_renderbuffer_storage(target u32, format u32, width int, height int) $foreign libgles 'glRenderbufferStorage'
fn gl_framebuffer_renderbuffer(target u32, attachment u32, renderbuffer_target u32, renderbuffer u32) $foreign libgles 'glFramebufferRenderbuffer'
fn gl_delete_renderbuffers(count int, renderbuffers &u32) $foreign libgles 'glDeleteRenderbuffers'
fn gl_check_framebuffer_status(target u32) u32 $foreign libgles 'glCheckFramebufferStatus'
fn gl_viewport(x int, y int, width int, height int) $foreign libgles 'glViewport'
fn gl_scissor(x int, y int, width int, height int) $foreign libgles 'glScissor'
fn gl_clear_color(r f32, g f32, b f32, a f32) $foreign libgles 'glClearColor'
fn gl_clear(mask u32) $foreign libgles 'glClear'
fn gl_enable(capability u32) $foreign libgles 'glEnable'
fn gl_disable(capability u32) $foreign libgles 'glDisable'
fn gl_depth_func(compare u32) $foreign libgles 'glDepthFunc'
fn gl_depth_mask(is_enabled u8) $foreign libgles 'glDepthMask'
fn gl_blend_func_separate(src_color u32, dst_color u32, src_alpha u32, dst_alpha u32) $foreign libgles 'glBlendFuncSeparate'
fn gl_read_pixels(x int, y int, width int, height int, format u32, type u32, pixels &void) $foreign libgles 'glReadPixels'
fn gl_gen_buffers(count int, ids &u32) $foreign libgles 'glGenBuffers'
fn gl_bind_buffer(target u32, buffer u32) $foreign libgles 'glBindBuffer'
fn gl_buffer_data(target u32, size isize, data &void, usage u32) $foreign libgles 'glBufferData'
fn gl_buffer_sub_data(target u32, offset isize, size isize, data &void) $foreign libgles 'glBufferSubData'
fn gl_delete_buffers(count int, buffers &u32) $foreign libgles 'glDeleteBuffers'
fn gl_create_shader(type u32) u32 $foreign libgles 'glCreateShader'
fn gl_shader_source(shader u32, count int, strings &&char, lengths &int) $foreign libgles 'glShaderSource'
fn gl_compile_shader(shader u32) $foreign libgles 'glCompileShader'
fn gl_delete_shader(shader u32) $foreign libgles 'glDeleteShader'
fn gl_get_shader_iv(shader u32, pname u32, value &int) $foreign libgles 'glGetShaderiv'
fn gl_get_shader_info_log(shader u32, max_len int, log_len &int, log &char) $foreign libgles 'glGetShaderInfoLog'
fn gl_create_program() u32 $foreign libgles 'glCreateProgram'
fn gl_attach_shader(program u32, shader u32) $foreign libgles 'glAttachShader'
fn gl_link_program(program u32) $foreign libgles 'glLinkProgram'
fn gl_get_program_iv(program u32, pname u32, value &int) $foreign libgles 'glGetProgramiv'
fn gl_use_program(program u32) $foreign libgles 'glUseProgram'
fn gl_delete_program(program u32) $foreign libgles 'glDeleteProgram'
fn gl_get_attrib_location(program u32, name &char) int $foreign libgles 'glGetAttribLocation'
fn gl_get_uniform_location(program u32, name &char) int $foreign libgles 'glGetUniformLocation'
fn gl_vertex_attrib_pointer(index u32, size int, type u32, normalized u8, stride int, offset &void) $foreign libgles 'glVertexAttribPointer'
fn gl_enable_vertex_attrib_array(index u32) $foreign libgles 'glEnableVertexAttribArray'
fn gl_disable_vertex_attrib_array(index u32) $foreign libgles 'glDisableVertexAttribArray'
fn gl_vertex_attrib4f(index u32, x f32, y f32, z f32, w f32) $foreign libgles 'glVertexAttrib4f'
fn gl_uniform_matrix4fv(location int, count int, transpose u8, value &f32) $foreign libgles 'glUniformMatrix4fv'
fn gl_uniform4f(location int, x f32, y f32, z f32, w f32) $foreign libgles 'glUniform4f'
fn gl_uniform1i(location int, value int) $foreign libgles 'glUniform1i'
fn gl_uniform1f(location int, value f32) $foreign libgles 'glUniform1f'
fn gl_uniform2f(location int, x f32, y f32) $foreign libgles 'glUniform2f'
fn gl_active_texture(texture u32) $foreign libgles 'glActiveTexture'
fn gl_draw_arrays(mode u32, first int, count int) $foreign libgles 'glDrawArrays'
fn gl_draw_elements(mode u32, count int, type u32, indices &void) $foreign libgles 'glDrawElements'
fn gl_get_error() u32 $foreign libgles 'glGetError'
fn gl_finish() $foreign libgles 'glFinish'
fn gl_pixel_store_i(pname u32, param int) $foreign libgles 'glPixelStorei'
fn gl_get_integer_v(pname u32, value &int) $foreign libgles 'glGetIntegerv'
fn gl_tex_storage_2d(target u32, levels int, internal_format u32, width int, height int) $foreign libgles 'glTexStorage2D'
fn gl_tex_sub_image_2d(target u32, level int, x int, y int, width int, height int, format u32, type u32, pixels &void) $foreign libgles 'glTexSubImage2D'
fn gl_renderbuffer_storage_multisample(target u32, samples int, format u32, width int, height int) $foreign libgles 'glRenderbufferStorageMultisample'
fn gl_blit_framebuffer(src_x0 int, src_y0 int, src_x1 int, src_y1 int, dst_x0 int, dst_y0 int, dst_x1 int, dst_y1 int, mask u32, filter u32) $foreign libgles 'glBlitFramebuffer'
fn gl_bind_image_texture(image_unit u32, texture u32, level int, is_layered u8, layer int, access u32, format u32) $foreign libgles 'glBindImageTexture'
fn gl_dispatch_compute(x u32, y u32, z u32) $foreign libgles 'glDispatchCompute'
fn gl_memory_barrier(barriers u32) $foreign libgles 'glMemoryBarrier'
fn gl_gen_vertex_arrays(count int, ids &u32) $foreign libgles 'glGenVertexArrays'
fn gl_bind_vertex_array(vertex_array u32) $foreign libgles 'glBindVertexArray'
fn gl_delete_vertex_arrays(count int, vertex_arrays &u32) $foreign libgles 'glDeleteVertexArrays'

// EGLGetPlatformDisplayFn is `eglGetPlatformDisplay` of EGL 1.5 or `eglGetPlatformDisplayEXT`.
@[c_abi]
alias EGLGetPlatformDisplayFn = fn (platform u32, native_display &void, attributes &void) &void

// egl_get_platform_display returns display of `platform`, or `nil` if EGL (< 1.5) has no platform displays.
fn egl_get_platform_display(platform u32, native_display &void) &void {
	// EGL 1.4 libraries do not export `eglGetPlatformDisplay`
	sym := egl_get_proc_address(&char('eglGetPlatformDisplay'.str))
	if sym == nil {
		sym = egl_get_proc_address(&char('eglGetPlatformDisplayEXT'.str))
	}
	if sym == nil {
		return nil
	}
	get_platform_display := EGLGetPlatformDisplayFn(sym)
	return get_platform_display(platform, native_display, nil)
}

// GLPlatform is the EGL part of `GLState`, a headless pbuffer context.
struct GLPlatform {
	egl_display &void
	egl_context &void
	egl_config  &void
	egl_surface &void
}

// gl_platform_setup makes an OpenGL ES 3 context on a 16 x 16 pbuffer current, or in a browser on the canvas of the
// page, render targets are framebuffers.
fn gl_platform_setup(gl &GLState, allocator mem.Allocator) ! {
	$if @os.wasm32_emcc {
		if w_gfx_em_gl_canvas_init() == 0 {
			return error('gfx: the gl backend needs a web page for its canvas'@error)
		}
	}
	egl_major := 0
	egl_minor := 0
	display := egl_get_display(c_egl_default_display)
	if display == nil || egl_initialize(display, &egl_major, &egl_minor) == u32(0) {
		// default display of Wayland or X11 session needs a native connection - others do not
		$if !@os.android {
			display = egl_get_platform_display(c_egl_platform_surfaceless, c_egl_default_display)
		}
		if display == nil || egl_initialize(display, &egl_major, &egl_minor) == u32(0) {
			return error('gfx: eglInitialize failed (egl error ${egl_get_error()})'@error)
		}
	}
	egl_bind_api(c_egl_opengl_es_api)
	// Android window surfaces use the context config apparently...
	// WebGL contexts has no pbuffers (canvas) ...
	surface_bits :: $if @os.android {
		c_egl_pbuffer_bit | c_egl_window_bit
	} $else $if @os.wasm32_emcc {
		c_egl_window_bit
	} $else {
		c_egl_pbuffer_bit
	}
	alpha_size :: $if @os.wasm32_emcc { 0 } $else { 8 }
	depth_size :: $if @os.wasm32_emcc { 0 } $else { 16 }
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
		alpha_size,
		c_egl_depth_size,
		depth_size,
		c_egl_none,
	}
	config := &void(0)
	config_count := 0
	if egl_choose_config(display, &config_attrs[0], &config, 1, &config_count) == u32(0) || config_count < 1 {
		egl_terminate(display)
		return error('gfx: eglChooseConfig found no RGBA8 config'@error)
	}
	surface := &void(0)
	$if @os.wasm32_emcc {
		surface = egl_create_canvas_surface(display, config, 0, nil)
	} $else {
		pbuffer_attrs := [5]int{c_egl_width, 16, c_egl_height, 16, c_egl_none}
		surface = egl_create_pbuffer_surface(display, config, &pbuffer_attrs[0])
	}
	context_attrs := [3]int{c_egl_context_client_version, 3, c_egl_none}
	egl_context :: egl_create_context(display, config, c_egl_no_context, &context_attrs[0])
	if egl_context == nil {
		egl_terminate(display)
		return error('gfx: eglCreateContext failed (egl error ${egl_get_error()})'@error)
	}
	if egl_make_current(display, surface, surface, egl_context) == u32(0) {
		egl_destroy_context(display, egl_context)
		egl_terminate(display)
		return error('gfx: eglMakeCurrent failed (egl error ${egl_get_error()})'@error)
	}
	gl.platform.egl_display = display
	gl.platform.egl_context = egl_context
	gl.platform.egl_config = config
	gl.platform.egl_surface = surface
	gl.glsl = glsl_es_dialect()
}

fn gl_platform_shutdown(gl &GLState) {
	if gl.platform.egl_display == nil {
		return
	}
	egl_make_current(gl.platform.egl_display, nil, nil, nil)
	if gl.platform.egl_context != nil {
		egl_destroy_context(gl.platform.egl_display, gl.platform.egl_context)
	}
	if gl.platform.egl_surface != nil {
		egl_destroy_surface(gl.platform.egl_display, gl.platform.egl_surface)
	}
	egl_terminate(gl.platform.egl_display)
}
