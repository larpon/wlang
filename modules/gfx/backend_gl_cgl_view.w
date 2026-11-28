// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Window presentation of the OpenGL backend on macOS. A window view gets an `NSOpenGLContext` that shares the textures
// of the backend context, `present` copies the window image into the back buffer of the view on the GPU and swaps it.
// The window image stays an ordinary image, it keeps its content between frames and `read_pixels` reads it.

c_cgl_swap_interval :: u64(222) // `NSOpenGLContextParameterSwapInterval`

// GLViewContext is the `NSOpenGLContext` of a window view.
struct GLViewContext {
	ns_context       &void
	read_framebuffer u32 // framebuffers are not shared between contexts
	width            int // size of the view back buffer after the last `update`
	height           int
}

// gl_make_view_context returns a new `GLViewContext` drawing into `NSView` `view`, swapped in step with the display if
// `is_vsync`.
fn (c &Context) gl_make_view_context(view &void, is_vsync bool) !&void {
	gl := c.gl_state()
	o := &gl.platform.objc
	if gl.platform.view_pixel_format == nil {
		return error('gfx: CGLChoosePixelFormat found no double buffered OpenGL 4.1 Core pixel format'@error)
	}
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	if gl.platform.ns_context == nil {
		gl.platform.ns_context = o.send_ptr(o.send(o.class_of('NSOpenGLContext'), o.sel('alloc')), o.sel('initWithCGLContextObj:'), gl.platform.cgl_context)
	}
	pixel_format :: o.send_ptr(o.send(o.class_of('NSOpenGLPixelFormat'), o.sel('alloc')), o.sel('initWithCGLPixelFormatObj:'), gl.platform.view_pixel_format)
	ns_context :: o.send_ptr_ptr(o.send(o.class_of('NSOpenGLContext'), o.sel('alloc')), o.sel('initWithFormat:shareContext:'), pixel_format, gl.platform.ns_context)
	o.send(pixel_format, o.sel('release'))
	if ns_context == nil {
		return error('gfx: creating an NSOpenGLContext for the window failed'@error)
	}
	// a Retina view gets a back buffer of its pixel size
	o.send_bool(view, o.sel('setWantsBestResolutionOpenGLSurface:'), i8(1))
	o.send_ptr(ns_context, o.sel('setView:'), view)
	view_context := &GLViewContext{
		ns_context: ns_context
		@allocator: c.allocator
	}
	c.gl_set_view_context_vsync(view_context, is_vsync)
	return view_context
}

fn (c &Context) gl_set_view_context_vsync(view_context_ptr &void, is_vsync bool) {
	o :: &c.gl_state().platform.objc
	view_context :: &GLViewContext(view_context_ptr)
	interval := i32(if is_vsync { 1 } else { 0 })
	o.send_ptr_u64(view_context.ns_context, o.sel('setValues:forParameter:'), &void(&interval), c_cgl_swap_interval)
}

// gl_present_view_context copies window image `image` of `width` x `height` pixels into the back buffer of the view of
// `view_context_ptr` and swaps it. The backend context is current again afterwards.
fn (c &Context) gl_present_view_context(view_context_ptr &void, image Image, width int, height int) ! {
	gl := c.gl_state()
	o := &gl.platform.objc
	view_context := &GLViewContext(view_context_ptr)
	slot :: c.image_slot(image)!
	pool :: o.pool_push()
	o.send(view_context.ns_context, o.sel('makeCurrentContext'))
	if width != view_context.width || height != view_context.height {
		// the back buffer follows the view size after `update`
		o.send(view_context.ns_context, o.sel('update'))
		view_context.width = width
		view_context.height = height
	}
	if view_context.read_framebuffer == u32(0) {
		gl_gen_framebuffers(1, &view_context.read_framebuffer)
	}
	gl_bind_framebuffer(c_gl_read_framebuffer, view_context.read_framebuffer)
	gl_framebuffer_texture_2d(c_gl_read_framebuffer, c_gl_color_attachment0, c_gl_texture_2d, slot.gl_texture, 0)
	// the back buffer is framebuffer 0, its rows are bottom-up like those of a render target
	gl_bind_framebuffer(c_gl_draw_framebuffer, 0)
	gl_blit_framebuffer(0, 0, width, height, 0, 0, width, height, c_gl_color_buffer_bit, u32(c_gl_nearest))
	o.send(view_context.ns_context, o.sel('flushBuffer'))
	gl.platform.set_current_context(gl.platform.cgl_context)
	o.pool_pop(pool)
}

fn (c &Context) gl_discard_view_context(view_context_ptr &void) {
	gl := c.gl_state()
	o := &gl.platform.objc
	view_context := &GLViewContext(view_context_ptr)
	if view_context.read_framebuffer != u32(0) {
		o.send(view_context.ns_context, o.sel('makeCurrentContext'))
		gl_delete_framebuffers(1, &view_context.read_framebuffer)
		gl.platform.set_current_context(gl.platform.cgl_context)
	}
	o.send(view_context.ns_context, o.sel('clearDrawable'))
	o.send(view_context.ns_context, o.sel('release'))
	c.allocator.free(view_context)
}
