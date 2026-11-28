// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl
$import mem

// The CGL platform of the OpenGL backend loads OpenGL.framework with `dl`, so it needs no headers or link flags and
// works the same on all W backends. The GL fns of the backend call the loaded functions of `__gl_functions`.

c_cgl_opengl_path :: '/System/Library/Frameworks/OpenGL.framework/OpenGL'
c_cgl_pfa_double_buffer :: 5 // `kCGLPFADoubleBuffer`
c_cgl_pfa_accelerated :: 73 // `kCGLPFAAccelerated`
c_cgl_pfa_allow_offline_renderers :: 96 // `kCGLPFAAllowOfflineRenderers`
c_cgl_pfa_opengl_profile :: 99 // `kCGLPFAOpenGLProfile`
c_cgl_opengl_core_profile :: 0x3200 // `kCGLOGLPVersion_3_2_Core`, the newest Core profile, OpenGL 4.1

// CGLError is `int`, CGL objects are opaque pointers.
@[c_abi]
alias CGLChoosePixelFormatFn = fn (attributes &int, pixel_format &&void, pixel_format_count &int) int

@[c_abi]
alias CGLCreateContextFn = fn (pixel_format &void, share_context &void, gl_context &&void) int

@[c_abi]
alias CGLObjectFn = fn (object &void) int

@[c_abi]
alias GLGenTexturesFn = fn (count int, ids &u32)

@[c_abi]
alias GLBindTextureFn = fn (target u32, texture u32)

@[c_abi]
alias GLTexImage2DFn = fn (target u32, level int, internal_format int, width int, height int, border int, format u32, type u32, pixels &void)

@[c_abi]
alias GLTexParameteriFn = fn (target u32, pname u32, param int)

@[c_abi]
alias GLDeleteTexturesFn = fn (count int, textures &u32)

@[c_abi]
alias GLGenFramebuffersFn = fn (count int, ids &u32)

@[c_abi]
alias GLBindFramebufferFn = fn (target u32, framebuffer u32)

@[c_abi]
alias GLFramebufferTexture2DFn = fn (target u32, attachment u32, texture_target u32, texture u32, level int)

@[c_abi]
alias GLDeleteFramebuffersFn = fn (count int, framebuffers &u32)

@[c_abi]
alias GLGenRenderbuffersFn = fn (count int, ids &u32)

@[c_abi]
alias GLBindRenderbufferFn = fn (target u32, renderbuffer u32)

@[c_abi]
alias GLRenderbufferStorageFn = fn (target u32, format u32, width int, height int)

@[c_abi]
alias GLFramebufferRenderbufferFn = fn (target u32, attachment u32, renderbuffer_target u32, renderbuffer u32)

@[c_abi]
alias GLDeleteRenderbuffersFn = fn (count int, renderbuffers &u32)

@[c_abi]
alias GLCheckFramebufferStatusFn = fn (target u32) u32

@[c_abi]
alias GLViewportFn = fn (x int, y int, width int, height int)

@[c_abi]
alias GLScissorFn = fn (x int, y int, width int, height int)

@[c_abi]
alias GLClearColorFn = fn (r f32, g f32, b f32, a f32)

@[c_abi]
alias GLClearFn = fn (mask u32)

@[c_abi]
alias GLEnableFn = fn (capability u32)

@[c_abi]
alias GLDisableFn = fn (capability u32)

@[c_abi]
alias GLDepthFuncFn = fn (compare u32)

@[c_abi]
alias GLDepthMaskFn = fn (is_enabled u8)

@[c_abi]
alias GLBlendFuncSeparateFn = fn (src_color u32, dst_color u32, src_alpha u32, dst_alpha u32)

@[c_abi]
alias GLReadPixelsFn = fn (x int, y int, width int, height int, format u32, type u32, pixels &void)

@[c_abi]
alias GLGenBuffersFn = fn (count int, ids &u32)

@[c_abi]
alias GLBindBufferFn = fn (target u32, buffer u32)

@[c_abi]
alias GLBufferDataFn = fn (target u32, size isize, data &void, usage u32)

@[c_abi]
alias GLBufferSubDataFn = fn (target u32, offset isize, size isize, data &void)

@[c_abi]
alias GLDeleteBuffersFn = fn (count int, buffers &u32)

@[c_abi]
alias GLCreateShaderFn = fn (type u32) u32

@[c_abi]
alias GLShaderSourceFn = fn (shader u32, count int, strings &&char, lengths &int)

@[c_abi]
alias GLCompileShaderFn = fn (shader u32)

@[c_abi]
alias GLDeleteShaderFn = fn (shader u32)

@[c_abi]
alias GLGetShaderivFn = fn (shader u32, pname u32, value &int)

@[c_abi]
alias GLGetShaderInfoLogFn = fn (shader u32, max_len int, log_len &int, log &char)

@[c_abi]
alias GLCreateProgramFn = fn () u32

@[c_abi]
alias GLAttachShaderFn = fn (program u32, shader u32)

@[c_abi]
alias GLLinkProgramFn = fn (program u32)

@[c_abi]
alias GLGetProgramivFn = fn (program u32, pname u32, value &int)

@[c_abi]
alias GLUseProgramFn = fn (program u32)

@[c_abi]
alias GLDeleteProgramFn = fn (program u32)

@[c_abi]
alias GLGetAttribLocationFn = fn (program u32, name &char) int

@[c_abi]
alias GLGetUniformLocationFn = fn (program u32, name &char) int

@[c_abi]
alias GLVertexAttribPointerFn = fn (index u32, size int, type u32, normalized u8, stride int, offset &void)

@[c_abi]
alias GLEnableVertexAttribArrayFn = fn (index u32)

@[c_abi]
alias GLDisableVertexAttribArrayFn = fn (index u32)

@[c_abi]
alias GLVertexAttrib4fFn = fn (index u32, x f32, y f32, z f32, w f32)

@[c_abi]
alias GLUniformMatrix4fvFn = fn (location int, count int, transpose u8, value &f32)

@[c_abi]
alias GLUniform4fFn = fn (location int, x f32, y f32, z f32, w f32)

@[c_abi]
alias GLUniform1iFn = fn (location int, value int)

@[c_abi]
alias GLUniform1fFn = fn (location int, value f32)

@[c_abi]
alias GLUniform2fFn = fn (location int, x f32, y f32)

@[c_abi]
alias GLActiveTextureFn = fn (texture u32)

@[c_abi]
alias GLDrawArraysFn = fn (mode u32, first int, count int)

@[c_abi]
alias GLDrawElementsFn = fn (mode u32, count int, type u32, indices &void)

@[c_abi]
alias GLGetErrorFn = fn () u32

@[c_abi]
alias GLFinishFn = fn ()

@[c_abi]
alias GLPixelStoreiFn = fn (pname u32, param int)

@[c_abi]
alias GLGetIntegervFn = fn (pname u32, value &int)

@[c_abi]
alias GLTexSubImage2DFn = fn (target u32, level int, x int, y int, width int, height int, format u32, type u32, pixels &void)

@[c_abi]
alias GLRenderbufferStorageMultisampleFn = fn (target u32, samples int, format u32, width int, height int)

@[c_abi]
alias GLBlitFramebufferFn = fn (src_x0 int, src_y0 int, src_x1 int, src_y1 int, dst_x0 int, dst_y0 int, dst_x1 int, dst_y1 int, mask u32, filter u32)

@[c_abi]
alias GLGenVertexArraysFn = fn (count int, ids &u32)

@[c_abi]
alias GLBindVertexArrayFn = fn (vertex_array u32)

@[c_abi]
alias GLDeleteVertexArraysFn = fn (count int, vertex_arrays &u32)

// GLFunctions contains the GL functions of OpenGL.framework.
struct GLFunctions {
	gen_textures                     GLGenTexturesFn
	bind_texture                     GLBindTextureFn
	tex_image_2d                     GLTexImage2DFn
	tex_parameter_i                  GLTexParameteriFn
	delete_textures                  GLDeleteTexturesFn
	gen_framebuffers                 GLGenFramebuffersFn
	bind_framebuffer                 GLBindFramebufferFn
	framebuffer_texture_2d           GLFramebufferTexture2DFn
	delete_framebuffers              GLDeleteFramebuffersFn
	gen_renderbuffers                GLGenRenderbuffersFn
	bind_renderbuffer                GLBindRenderbufferFn
	renderbuffer_storage             GLRenderbufferStorageFn
	framebuffer_renderbuffer         GLFramebufferRenderbufferFn
	delete_renderbuffers             GLDeleteRenderbuffersFn
	check_framebuffer_status         GLCheckFramebufferStatusFn
	viewport                         GLViewportFn
	scissor                          GLScissorFn
	clear_color                      GLClearColorFn
	clear                            GLClearFn
	enable                           GLEnableFn
	disable                          GLDisableFn
	depth_func                       GLDepthFuncFn
	depth_mask                       GLDepthMaskFn
	blend_func_separate              GLBlendFuncSeparateFn
	read_pixels                      GLReadPixelsFn
	gen_buffers                      GLGenBuffersFn
	bind_buffer                      GLBindBufferFn
	buffer_data                      GLBufferDataFn
	buffer_sub_data                  GLBufferSubDataFn
	delete_buffers                   GLDeleteBuffersFn
	create_shader                    GLCreateShaderFn
	shader_source                    GLShaderSourceFn
	compile_shader                   GLCompileShaderFn
	delete_shader                    GLDeleteShaderFn
	get_shader_iv                    GLGetShaderivFn
	get_shader_info_log              GLGetShaderInfoLogFn
	create_program                   GLCreateProgramFn
	attach_shader                    GLAttachShaderFn
	link_program                     GLLinkProgramFn
	get_program_iv                   GLGetProgramivFn
	use_program                      GLUseProgramFn
	delete_program                   GLDeleteProgramFn
	get_attrib_location              GLGetAttribLocationFn
	get_uniform_location             GLGetUniformLocationFn
	vertex_attrib_pointer            GLVertexAttribPointerFn
	enable_vertex_attrib_array       GLEnableVertexAttribArrayFn
	disable_vertex_attrib_array      GLDisableVertexAttribArrayFn
	vertex_attrib4f                  GLVertexAttrib4fFn
	uniform_matrix4fv                GLUniformMatrix4fvFn
	uniform4f                        GLUniform4fFn
	uniform1i                        GLUniform1iFn
	uniform1f                        GLUniform1fFn
	uniform2f                        GLUniform2fFn
	active_texture                   GLActiveTextureFn
	draw_arrays                      GLDrawArraysFn
	draw_elements                    GLDrawElementsFn
	get_error                        GLGetErrorFn
	finish                           GLFinishFn
	pixel_store_i                    GLPixelStoreiFn
	get_integer_v                    GLGetIntegervFn
	tex_sub_image_2d                 GLTexSubImage2DFn
	renderbuffer_storage_multisample GLRenderbufferStorageMultisampleFn
	blit_framebuffer                 GLBlitFramebufferFn
	gen_vertex_arrays                GLGenVertexArraysFn
	bind_vertex_array                GLBindVertexArrayFn
	delete_vertex_arrays             GLDeleteVertexArraysFn
}

// GLPlatform is the CGL part of `GLState`, a context of the OpenGL 4.1 Core profile without a drawable.
struct GLPlatform {
	library              &void
	cgl_context          &void
	view_pixel_format    &void // double buffered `CGLPixelFormatObj` of window view contexts
	ns_context           &void // `NSOpenGLContext` of `cgl_context`, the share context of window view contexts
	objc                 ObjC
	set_current_context  CGLObjectFn
	destroy_context      CGLObjectFn
	destroy_pixel_format CGLObjectFn
	functions            GLFunctions
}

// __gl_functions is the GL functions of the current CGL context, a thread has one current GL context.
__gl_functions := &GLFunctions(nil)

fn gl_cgl_symbol(library &void, name string) !&void {
	address :: dl.sym(library, name)
	if address == nil {
		return error('gfx: OpenGL.framework has no `${name}`'@error)
	}
	return address
}

// gl_platform_setup makes an OpenGL 4.1 Core context current, render targets are framebuffers. A hardware renderer
// is preferred over the software renderer.
fn gl_platform_setup(gl &GLState, allocator mem.Allocator) ! {
	library :: dl.open(c_cgl_opengl_path, dl.c_rtld_now)
	if library == nil {
		return error('gfx: can not load ${c_cgl_opengl_path}'@error)
	}
	choose_pixel_format :: CGLChoosePixelFormatFn(gl_cgl_symbol(library, 'CGLChoosePixelFormat')!)
	create_context :: CGLCreateContextFn(gl_cgl_symbol(library, 'CGLCreateContext')!)
	destroy_pixel_format :: CGLObjectFn(gl_cgl_symbol(library, 'CGLDestroyPixelFormat')!)
	set_current_context :: CGLObjectFn(gl_cgl_symbol(library, 'CGLSetCurrentContext')!)
	destroy_context :: CGLObjectFn(gl_cgl_symbol(library, 'CGLDestroyContext')!)
	attributes := [6]int{
		c_cgl_pfa_opengl_profile, c_cgl_opengl_core_profile, c_cgl_pfa_allow_offline_renderers,
		c_cgl_pfa_accelerated, 0, 0,
	}
	pixel_format := &void(nil)
	pixel_format_count := 0
	if choose_pixel_format(&attributes[0], &pixel_format, &pixel_format_count) != 0 || pixel_format == nil {
		// without `kCGLPFAAccelerated` CGL may pick the software renderer
		attributes[3] = 0
		if choose_pixel_format(&attributes[0], &pixel_format, &pixel_format_count) != 0 || pixel_format == nil {
			return error('gfx: CGLChoosePixelFormat found no OpenGL 4.1 Core pixel format'@error)
		}
	}
	cgl_context := &void(nil)
	create_error :: create_context(pixel_format, nil, &cgl_context)
	destroy_pixel_format(pixel_format)
	// window view contexts share the textures, their swapped back buffer needs a double buffered pixel format
	view_attributes := [7]int{
		c_cgl_pfa_opengl_profile,
		c_cgl_opengl_core_profile,
		c_cgl_pfa_allow_offline_renderers,
		c_cgl_pfa_double_buffer,
		attributes[3],
		0,
		0,
	}
	view_pixel_format := &void(nil)
	choose_pixel_format(&view_attributes[0], &view_pixel_format, &pixel_format_count)
	if create_error != 0 || cgl_context == nil {
		return error('gfx: CGLCreateContext failed (CGL error ${create_error})'@error)
	}
	if set_current_context(cgl_context) != 0 {
		destroy_context(cgl_context)
		return error('gfx: CGLSetCurrentContext failed'@error)
	}
	gl.platform.library = library
	gl.platform.cgl_context = cgl_context
	gl.platform.view_pixel_format = view_pixel_format
	gl.platform.objc = objc_load(allocator)!
	gl.platform.set_current_context = set_current_context
	gl.platform.destroy_context = destroy_context
	gl.platform.destroy_pixel_format = destroy_pixel_format
	gl.platform.functions = GLFunctions{
		gen_textures:                     GLGenTexturesFn(gl_cgl_symbol(library, 'glGenTextures')!)
		bind_texture:                     GLBindTextureFn(gl_cgl_symbol(library, 'glBindTexture')!)
		tex_image_2d:                     GLTexImage2DFn(gl_cgl_symbol(library, 'glTexImage2D')!)
		tex_parameter_i:                  GLTexParameteriFn(gl_cgl_symbol(library, 'glTexParameteri')!)
		delete_textures:                  GLDeleteTexturesFn(gl_cgl_symbol(library, 'glDeleteTextures')!)
		gen_framebuffers:                 GLGenFramebuffersFn(gl_cgl_symbol(library, 'glGenFramebuffers')!)
		bind_framebuffer:                 GLBindFramebufferFn(gl_cgl_symbol(library, 'glBindFramebuffer')!)
		framebuffer_texture_2d:           GLFramebufferTexture2DFn(gl_cgl_symbol(library, 'glFramebufferTexture2D')!)
		delete_framebuffers:              GLDeleteFramebuffersFn(gl_cgl_symbol(library, 'glDeleteFramebuffers')!)
		gen_renderbuffers:                GLGenRenderbuffersFn(gl_cgl_symbol(library, 'glGenRenderbuffers')!)
		bind_renderbuffer:                GLBindRenderbufferFn(gl_cgl_symbol(library, 'glBindRenderbuffer')!)
		renderbuffer_storage:             GLRenderbufferStorageFn(gl_cgl_symbol(library, 'glRenderbufferStorage')!)
		framebuffer_renderbuffer:         GLFramebufferRenderbufferFn(gl_cgl_symbol(library, 'glFramebufferRenderbuffer')!)
		delete_renderbuffers:             GLDeleteRenderbuffersFn(gl_cgl_symbol(library, 'glDeleteRenderbuffers')!)
		check_framebuffer_status:         GLCheckFramebufferStatusFn(gl_cgl_symbol(library, 'glCheckFramebufferStatus')!)
		viewport:                         GLViewportFn(gl_cgl_symbol(library, 'glViewport')!)
		scissor:                          GLScissorFn(gl_cgl_symbol(library, 'glScissor')!)
		clear_color:                      GLClearColorFn(gl_cgl_symbol(library, 'glClearColor')!)
		clear:                            GLClearFn(gl_cgl_symbol(library, 'glClear')!)
		enable:                           GLEnableFn(gl_cgl_symbol(library, 'glEnable')!)
		disable:                          GLDisableFn(gl_cgl_symbol(library, 'glDisable')!)
		depth_func:                       GLDepthFuncFn(gl_cgl_symbol(library, 'glDepthFunc')!)
		depth_mask:                       GLDepthMaskFn(gl_cgl_symbol(library, 'glDepthMask')!)
		blend_func_separate:              GLBlendFuncSeparateFn(gl_cgl_symbol(library, 'glBlendFuncSeparate')!)
		read_pixels:                      GLReadPixelsFn(gl_cgl_symbol(library, 'glReadPixels')!)
		gen_buffers:                      GLGenBuffersFn(gl_cgl_symbol(library, 'glGenBuffers')!)
		bind_buffer:                      GLBindBufferFn(gl_cgl_symbol(library, 'glBindBuffer')!)
		buffer_data:                      GLBufferDataFn(gl_cgl_symbol(library, 'glBufferData')!)
		buffer_sub_data:                  GLBufferSubDataFn(gl_cgl_symbol(library, 'glBufferSubData')!)
		delete_buffers:                   GLDeleteBuffersFn(gl_cgl_symbol(library, 'glDeleteBuffers')!)
		create_shader:                    GLCreateShaderFn(gl_cgl_symbol(library, 'glCreateShader')!)
		shader_source:                    GLShaderSourceFn(gl_cgl_symbol(library, 'glShaderSource')!)
		compile_shader:                   GLCompileShaderFn(gl_cgl_symbol(library, 'glCompileShader')!)
		delete_shader:                    GLDeleteShaderFn(gl_cgl_symbol(library, 'glDeleteShader')!)
		get_shader_iv:                    GLGetShaderivFn(gl_cgl_symbol(library, 'glGetShaderiv')!)
		get_shader_info_log:              GLGetShaderInfoLogFn(gl_cgl_symbol(library, 'glGetShaderInfoLog')!)
		create_program:                   GLCreateProgramFn(gl_cgl_symbol(library, 'glCreateProgram')!)
		attach_shader:                    GLAttachShaderFn(gl_cgl_symbol(library, 'glAttachShader')!)
		link_program:                     GLLinkProgramFn(gl_cgl_symbol(library, 'glLinkProgram')!)
		get_program_iv:                   GLGetProgramivFn(gl_cgl_symbol(library, 'glGetProgramiv')!)
		use_program:                      GLUseProgramFn(gl_cgl_symbol(library, 'glUseProgram')!)
		delete_program:                   GLDeleteProgramFn(gl_cgl_symbol(library, 'glDeleteProgram')!)
		get_attrib_location:              GLGetAttribLocationFn(gl_cgl_symbol(library, 'glGetAttribLocation')!)
		get_uniform_location:             GLGetUniformLocationFn(gl_cgl_symbol(library, 'glGetUniformLocation')!)
		vertex_attrib_pointer:            GLVertexAttribPointerFn(gl_cgl_symbol(library, 'glVertexAttribPointer')!)
		enable_vertex_attrib_array:       GLEnableVertexAttribArrayFn(gl_cgl_symbol(library, 'glEnableVertexAttribArray')!)
		disable_vertex_attrib_array:      GLDisableVertexAttribArrayFn(gl_cgl_symbol(library, 'glDisableVertexAttribArray')!)
		vertex_attrib4f:                  GLVertexAttrib4fFn(gl_cgl_symbol(library, 'glVertexAttrib4f')!)
		uniform_matrix4fv:                GLUniformMatrix4fvFn(gl_cgl_symbol(library, 'glUniformMatrix4fv')!)
		uniform4f:                        GLUniform4fFn(gl_cgl_symbol(library, 'glUniform4f')!)
		uniform1i:                        GLUniform1iFn(gl_cgl_symbol(library, 'glUniform1i')!)
		uniform1f:                        GLUniform1fFn(gl_cgl_symbol(library, 'glUniform1f')!)
		uniform2f:                        GLUniform2fFn(gl_cgl_symbol(library, 'glUniform2f')!)
		active_texture:                   GLActiveTextureFn(gl_cgl_symbol(library, 'glActiveTexture')!)
		draw_arrays:                      GLDrawArraysFn(gl_cgl_symbol(library, 'glDrawArrays')!)
		draw_elements:                    GLDrawElementsFn(gl_cgl_symbol(library, 'glDrawElements')!)
		get_error:                        GLGetErrorFn(gl_cgl_symbol(library, 'glGetError')!)
		finish:                           GLFinishFn(gl_cgl_symbol(library, 'glFinish')!)
		pixel_store_i:                    GLPixelStoreiFn(gl_cgl_symbol(library, 'glPixelStorei')!)
		get_integer_v:                    GLGetIntegervFn(gl_cgl_symbol(library, 'glGetIntegerv')!)
		tex_sub_image_2d:                 GLTexSubImage2DFn(gl_cgl_symbol(library, 'glTexSubImage2D')!)
		renderbuffer_storage_multisample: GLRenderbufferStorageMultisampleFn(gl_cgl_symbol(library, 'glRenderbufferStorageMultisample')!)
		blit_framebuffer:                 GLBlitFramebufferFn(gl_cgl_symbol(library, 'glBlitFramebuffer')!)
		gen_vertex_arrays:                GLGenVertexArraysFn(gl_cgl_symbol(library, 'glGenVertexArrays')!)
		bind_vertex_array:                GLBindVertexArrayFn(gl_cgl_symbol(library, 'glBindVertexArray')!)
		delete_vertex_arrays:             GLDeleteVertexArraysFn(gl_cgl_symbol(library, 'glDeleteVertexArrays')!)
	}
	__gl_functions = &gl.platform.functions
	gl.glsl = glsl_core_dialect()
}

fn gl_platform_shutdown(gl &GLState) {
	if gl.platform.cgl_context == nil {
		return
	}
	if gl.platform.ns_context != nil {
		gl.platform.objc.send(gl.platform.ns_context, gl.platform.objc.sel('release'))
		gl.platform.ns_context = nil
	}
	if gl.platform.view_pixel_format != nil {
		gl.platform.destroy_pixel_format(gl.platform.view_pixel_format)
		gl.platform.view_pixel_format = nil
	}
	gl.platform.set_current_context(nil)
	gl.platform.destroy_context(gl.platform.cgl_context)
	gl.platform.cgl_context = nil
	if __gl_functions == &gl.platform.functions {
		__gl_functions = nil
	}
}

$load './backend_gl_cgl_view.w'

// GL fns of the backend, the same as the `$foreign` fns of `backend_gl_egl.w`
fn gl_gen_textures(count int, ids &u32) {
	__gl_functions.gen_textures(count, ids)
}

fn gl_bind_texture(target u32, texture u32) {
	__gl_functions.bind_texture(target, texture)
}

fn gl_tex_image_2d(target u32, level int, internal_format int, width int, height int, border int, format u32, type u32, pixels &void) {
	__gl_functions.tex_image_2d(target, level, internal_format, width, height, border, format, type, pixels)
}

fn gl_tex_parameter_i(target u32, pname u32, param int) {
	__gl_functions.tex_parameter_i(target, pname, param)
}

fn gl_delete_textures(count int, textures &u32) {
	__gl_functions.delete_textures(count, textures)
}

fn gl_gen_framebuffers(count int, ids &u32) {
	__gl_functions.gen_framebuffers(count, ids)
}

fn gl_bind_framebuffer(target u32, framebuffer u32) {
	__gl_functions.bind_framebuffer(target, framebuffer)
}

fn gl_framebuffer_texture_2d(target u32, attachment u32, texture_target u32, texture u32, level int) {
	__gl_functions.framebuffer_texture_2d(target, attachment, texture_target, texture, level)
}

fn gl_delete_framebuffers(count int, framebuffers &u32) {
	__gl_functions.delete_framebuffers(count, framebuffers)
}

fn gl_gen_renderbuffers(count int, ids &u32) {
	__gl_functions.gen_renderbuffers(count, ids)
}

fn gl_bind_renderbuffer(target u32, renderbuffer u32) {
	__gl_functions.bind_renderbuffer(target, renderbuffer)
}

fn gl_renderbuffer_storage(target u32, format u32, width int, height int) {
	__gl_functions.renderbuffer_storage(target, format, width, height)
}

fn gl_framebuffer_renderbuffer(target u32, attachment u32, renderbuffer_target u32, renderbuffer u32) {
	__gl_functions.framebuffer_renderbuffer(target, attachment, renderbuffer_target, renderbuffer)
}

fn gl_delete_renderbuffers(count int, renderbuffers &u32) {
	__gl_functions.delete_renderbuffers(count, renderbuffers)
}

fn gl_check_framebuffer_status(target u32) u32 {
	return __gl_functions.check_framebuffer_status(target)
}

fn gl_viewport(x int, y int, width int, height int) {
	__gl_functions.viewport(x, y, width, height)
}

fn gl_scissor(x int, y int, width int, height int) {
	__gl_functions.scissor(x, y, width, height)
}

fn gl_clear_color(r f32, g f32, b f32, a f32) {
	__gl_functions.clear_color(r, g, b, a)
}

fn gl_clear(mask u32) {
	__gl_functions.clear(mask)
}

fn gl_enable(capability u32) {
	__gl_functions.enable(capability)
}

fn gl_disable(capability u32) {
	__gl_functions.disable(capability)
}

fn gl_depth_func(compare u32) {
	__gl_functions.depth_func(compare)
}

fn gl_depth_mask(is_enabled u8) {
	__gl_functions.depth_mask(is_enabled)
}

fn gl_blend_func_separate(src_color u32, dst_color u32, src_alpha u32, dst_alpha u32) {
	__gl_functions.blend_func_separate(src_color, dst_color, src_alpha, dst_alpha)
}

fn gl_read_pixels(x int, y int, width int, height int, format u32, type u32, pixels &void) {
	__gl_functions.read_pixels(x, y, width, height, format, type, pixels)
}

fn gl_gen_buffers(count int, ids &u32) {
	__gl_functions.gen_buffers(count, ids)
}

fn gl_bind_buffer(target u32, buffer u32) {
	__gl_functions.bind_buffer(target, buffer)
}

fn gl_buffer_data(target u32, size isize, data &void, usage u32) {
	__gl_functions.buffer_data(target, size, data, usage)
}

fn gl_buffer_sub_data(target u32, offset isize, size isize, data &void) {
	__gl_functions.buffer_sub_data(target, offset, size, data)
}

fn gl_delete_buffers(count int, buffers &u32) {
	__gl_functions.delete_buffers(count, buffers)
}

fn gl_create_shader(type u32) u32 {
	return __gl_functions.create_shader(type)
}

fn gl_shader_source(shader u32, count int, strings &&char, lengths &int) {
	__gl_functions.shader_source(shader, count, strings, lengths)
}

fn gl_compile_shader(shader u32) {
	__gl_functions.compile_shader(shader)
}

fn gl_delete_shader(shader u32) {
	__gl_functions.delete_shader(shader)
}

fn gl_get_shader_iv(shader u32, pname u32, value &int) {
	__gl_functions.get_shader_iv(shader, pname, value)
}

fn gl_get_shader_info_log(shader u32, max_len int, log_len &int, log &char) {
	__gl_functions.get_shader_info_log(shader, max_len, log_len, log)
}

fn gl_create_program() u32 {
	return __gl_functions.create_program()
}

fn gl_attach_shader(program u32, shader u32) {
	__gl_functions.attach_shader(program, shader)
}

fn gl_link_program(program u32) {
	__gl_functions.link_program(program)
}

fn gl_get_program_iv(program u32, pname u32, value &int) {
	__gl_functions.get_program_iv(program, pname, value)
}

fn gl_use_program(program u32) {
	__gl_functions.use_program(program)
}

fn gl_delete_program(program u32) {
	__gl_functions.delete_program(program)
}

fn gl_get_attrib_location(program u32, name &char) int {
	return __gl_functions.get_attrib_location(program, name)
}

fn gl_get_uniform_location(program u32, name &char) int {
	return __gl_functions.get_uniform_location(program, name)
}

fn gl_vertex_attrib_pointer(index u32, size int, type u32, normalized u8, stride int, offset &void) {
	__gl_functions.vertex_attrib_pointer(index, size, type, normalized, stride, offset)
}

fn gl_enable_vertex_attrib_array(index u32) {
	__gl_functions.enable_vertex_attrib_array(index)
}

fn gl_disable_vertex_attrib_array(index u32) {
	__gl_functions.disable_vertex_attrib_array(index)
}

fn gl_vertex_attrib4f(index u32, x f32, y f32, z f32, w f32) {
	__gl_functions.vertex_attrib4f(index, x, y, z, w)
}

fn gl_uniform_matrix4fv(location int, count int, transpose u8, value &f32) {
	__gl_functions.uniform_matrix4fv(location, count, transpose, value)
}

fn gl_uniform4f(location int, x f32, y f32, z f32, w f32) {
	__gl_functions.uniform4f(location, x, y, z, w)
}

fn gl_uniform1i(location int, value int) {
	__gl_functions.uniform1i(location, value)
}

fn gl_uniform1f(location int, value f32) {
	__gl_functions.uniform1f(location, value)
}

fn gl_uniform2f(location int, x f32, y f32) {
	__gl_functions.uniform2f(location, x, y)
}

fn gl_active_texture(texture u32) {
	__gl_functions.active_texture(texture)
}

fn gl_draw_arrays(mode u32, first int, count int) {
	__gl_functions.draw_arrays(mode, first, count)
}

fn gl_draw_elements(mode u32, count int, type u32, indices &void) {
	__gl_functions.draw_elements(mode, count, type, indices)
}

fn gl_get_error() u32 {
	return __gl_functions.get_error()
}

fn gl_finish() {
	__gl_functions.finish()
}

fn gl_pixel_store_i(pname u32, param int) {
	__gl_functions.pixel_store_i(pname, param)
}

fn gl_get_integer_v(pname u32, value &int) {
	__gl_functions.get_integer_v(pname, value)
}

fn gl_tex_sub_image_2d(target u32, level int, x int, y int, width int, height int, format u32, type u32, pixels &void) {
	__gl_functions.tex_sub_image_2d(target, level, x, y, width, height, format, type, pixels)
}

fn gl_renderbuffer_storage_multisample(target u32, samples int, format u32, width int, height int) {
	__gl_functions.renderbuffer_storage_multisample(target, samples, format, width, height)
}

fn gl_blit_framebuffer(src_x0 int, src_y0 int, src_x1 int, src_y1 int, dst_x0 int, dst_y0 int, dst_x1 int, dst_y1 int, mask u32, filter u32) {
	__gl_functions.blit_framebuffer(src_x0, src_y0, src_x1, src_y1, dst_x0, dst_y0, dst_x1, dst_y1, mask, filter)
}

fn gl_gen_vertex_arrays(count int, ids &u32) {
	__gl_functions.gen_vertex_arrays(count, ids)
}

fn gl_bind_vertex_array(vertex_array u32) {
	__gl_functions.bind_vertex_array(vertex_array)
}

fn gl_delete_vertex_arrays(count int, vertex_arrays &u32) {
	__gl_functions.delete_vertex_arrays(count, vertex_arrays)
}
