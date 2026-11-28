// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Window presentation of the WebGPU backend on Windows. A window gets a `WGPUSurface` of its `HWND`, `present` draws the
// window image into the current surface texture on the GPU and presents it. WebGPU copies textures of one format only,
// the draw converts rgba to the surface format. The window image stays an ordinary image, it keeps its content between
// frames and `read_pixels` reads it.

@[foreign]
struct WGPUSurfaceSourceWindowsHWND {
	chain     WGPUChainedStruct
	hinstance &void
	hwnd      &void
}

@[foreign]
struct WGPUSurfaceDescriptor {
	nextInChain &void
	label       WGPUStringView
}

@[foreign]
struct WGPUSurfaceConfiguration {
	nextInChain     &void
	device          &void
	format          u32
	usage           u64
	width           u32
	height          u32
	viewFormatCount usize
	viewFormats     &void
	alphaMode       u32
	presentMode     u32
}

@[foreign]
struct WGPUSurfaceCapabilities {
	nextInChain      &void
	usages           u64
	formatCount      usize
	formats          &u32
	presentModeCount usize
	presentModes     &u32
	alphaModeCount   usize
	alphaModes       &u32
}

@[foreign]
struct WGPUSurfaceTexture {
	nextInChain &void
	texture     &void
	status      u32
}

fn wgpu_instance_create_surface(instance &void, desc &WGPUSurfaceDescriptor) &void $foreign libwgpu 'wgpuInstanceCreateSurface'
fn wgpu_surface_get_capabilities(surface &void, adapter &void, capabilities &WGPUSurfaceCapabilities) u32 $foreign libwgpu 'wgpuSurfaceGetCapabilities'
fn wgpu_surface_capabilities_free_members(capabilities WGPUSurfaceCapabilities) $foreign libwgpu 'wgpuSurfaceCapabilitiesFreeMembers'
fn wgpu_surface_configure(surface &void, config &WGPUSurfaceConfiguration) $foreign libwgpu 'wgpuSurfaceConfigure'
fn wgpu_surface_unconfigure(surface &void) $foreign libwgpu 'wgpuSurfaceUnconfigure'
fn wgpu_surface_get_current_texture(surface &void, surface_texture &WGPUSurfaceTexture) $foreign libwgpu 'wgpuSurfaceGetCurrentTexture'
fn wgpu_surface_present(surface &void) u32 $foreign libwgpu 'wgpuSurfacePresent'
fn wgpu_surface_release(surface &void) $foreign libwgpu 'wgpuSurfaceRelease'

c_wgpu_stype_surface_source_windows_hwnd :: u32(5)
c_wgpu_format_bgra8unorm :: u32(0x1B)
c_wgpu_status_success :: u32(1)
c_wgpu_present_mode_fifo :: u32(1) // waits for the display, supported by all surfaces
c_wgpu_present_mode_immediate :: u32(3)
c_wgpu_present_mode_mailbox :: u32(4)
c_wgpu_composite_alpha_auto :: u32(0)
c_wgpu_surface_texture_success_optimal :: u32(1)
c_wgpu_surface_texture_success_suboptimal :: u32(2)
c_wgpu_surface_texture_timeout :: u32(3)
c_wgpu_surface_texture_outdated :: u32(4)
c_wgpu_surface_texture_lost :: u32(5)
c_wgpu_present_wgsl :: '@group(0) @binding(0) var window_image: texture_2d<f32>;
struct PresentOut {
	@builtin(position) pos: vec4<f32>,
};
// one triangle covers the clip space square
@vertex fn present_vs(@builtin(vertex_index) index: u32) -> PresentOut {
	let uv = vec2<f32>(f32((index << 1u) & 2u), f32(index & 2u));
	var out: PresentOut;
	out.pos = vec4<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
	return out;
}
@fragment fn present_fs(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
	let last = vec2<i32>(textureDimensions(window_image)) - vec2<i32>(1, 1);
	return textureLoad(window_image, min(vec2<i32>(pos.xy), last), 0);
}
' // WGSL of the window image draw into a surface texture

// WGPUWindowSurface is the surface of a window.
struct WGPUWindowSurface {
	surface          &void // `WGPUSurface`
	present_pipeline &void // `WGPURenderPipeline` drawing the window image in `format`
	format           u32
	width            int // size of the configured surface textures, `0` before the configuration
	height           int
	is_vsync         bool
	is_stale         bool // the surface is configured again before the next present
}

// wgpu_make_window_surface returns a new `WGPUWindowSurface` presenting to window `hwnd` of module `hinstance`, in step
// with the display if `is_vsync`. The surface is configured on the first present.
fn (c &Context) wgpu_make_window_surface(hinstance &void, hwnd &void, is_vsync bool) !&void {
	s := c.wgpu_state()
	source := WGPUSurfaceSourceWindowsHWND{
		chain:     WGPUChainedStruct{
			sType: c_wgpu_stype_surface_source_windows_hwnd
		}
		hinstance: hinstance
		hwnd:      hwnd
	}
	surface_desc := WGPUSurfaceDescriptor{
		nextInChain: &void(&source)
	}
	surface :: wgpu_instance_create_surface(s.instance, &surface_desc)
	if surface == nil {
		return error('gfx: wgpuInstanceCreateSurface failed for the window'@error)
	}
	capabilities := WGPUSurfaceCapabilities{}
	if wgpu_surface_get_capabilities(surface, s.adapter, &capabilities) != c_wgpu_status_success
		|| capabilities.formatCount == usize(0) {
		wgpu_surface_release(surface)
		return error('gfx: the WebGPU adapter can not present to the window'@error)
	}
	format := capabilities.formats[0]
	for i := 0; i < int(capabilities.formatCount); i++ {
		if capabilities.formats[i] == c_wgpu_format_bgra8unorm || capabilities.formats[i] == c_wgpu_format_rgba8unorm {
			format = capabilities.formats[i]
			break
		}
	}
	wgpu_surface_capabilities_free_members(capabilities)
	ws := &WGPUWindowSurface{
		surface:    surface
		format:     format
		is_vsync:   is_vsync
		@allocator: c.allocator
	}
	ws.present_pipeline = s.make_present_pipeline(format)
	if ws.present_pipeline == nil {
		wgpu_surface_release(surface)
		c.allocator.free(ws)
		return error('gfx: creating the WebGPU present pipeline failed'@error)
	}
	return ws
}

// make_present_pipeline returns a new `WGPURenderPipeline` drawing the window image into textures of `format`, or `nil`.
fn (s &WGPUState) make_present_pipeline(format u32) &void {
	module :: s.make_shader_module(c_wgpu_present_wgsl)
	if module == nil {
		return nil
	}
	vertex_entry_point :: 'present_vs'
	fragment_entry_point :: 'present_fs'
	color_target := WGPUColorTargetState{
		format:    format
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
	pipeline_desc := WGPURenderPipelineDescriptor{
		vertex:      WGPUVertexState{
			module:     module
			entryPoint: WGPUStringView{
				data:   &char(vertex_entry_point.str)
				length: usize(vertex_entry_point.len)
			}
		}
		primitive:   WGPUPrimitiveState{
			topology:  c_wgpu_topology_triangle
			frontFace: c_wgpu_front_face_ccw
			cullMode:  c_wgpu_cull_mode_none
		}
		multisample: WGPUMultisampleState{
			count: u32(1)
			mask:  u32(0xffffffff)
		}
		fragment:    &void(&fragment_state)
	}
	pipeline :: wgpu_device_create_render_pipeline(s.device, &pipeline_desc)
	wgpu_shader_module_release(module)
	return pipeline
}

// wgpu_configure_window_surface configures the surface of `ws` for `width` x `height` pixels and the present mode of
// its vsync. A window without area stays unconfigured.
fn (c &Context) wgpu_configure_window_surface(ws &WGPUWindowSurface, width int, height int) {
	s :: c.wgpu_state()
	ws.is_stale = false
	ws.width = width
	ws.height = height
	if width <= 0 || height <= 0 {
		return
	}
	config := WGPUSurfaceConfiguration{
		device:      s.device
		format:      ws.format
		usage:       c_wgpu_texture_usage_render_attachment
		width:       u32(width)
		height:      u32(height)
		alphaMode:   c_wgpu_composite_alpha_auto
		presentMode: c.wgpu_present_mode(ws)
	}
	wgpu_surface_configure(ws.surface, &config)
}

// wgpu_present_mode returns FIFO if the surface of `ws` has vsync, else the mailbox or immediate mode the surface
// has, else FIFO.
fn (c &Context) wgpu_present_mode(ws &WGPUWindowSurface) u32 {
	if ws.is_vsync {
		return c_wgpu_present_mode_fifo
	}
	s :: c.wgpu_state()
	capabilities := WGPUSurfaceCapabilities{}
	if wgpu_surface_get_capabilities(ws.surface, s.adapter, &capabilities) != c_wgpu_status_success {
		return c_wgpu_present_mode_fifo
	}
	mode := c_wgpu_present_mode_fifo
	for preferred in [2]u32{c_wgpu_present_mode_mailbox, c_wgpu_present_mode_immediate} {
		for i := 0; i < int(capabilities.presentModeCount) && mode == c_wgpu_present_mode_fifo; i++ {
			if capabilities.presentModes[i] == preferred {
				mode = preferred
			}
		}
	}
	wgpu_surface_capabilities_free_members(capabilities)
	return mode
}

// wgpu_set_window_surface_vsync configures the surface with the present mode of `is_vsync` before the next present.
fn (c &Context) wgpu_set_window_surface_vsync(surface_ptr &void, is_vsync bool) {
	ws := &WGPUWindowSurface(surface_ptr)
	if ws.is_vsync != is_vsync {
		ws.is_vsync = is_vsync
		ws.is_stale = true
	}
}

fn (c &Context) wgpu_discard_window_surface(surface_ptr &void) {
	ws := &WGPUWindowSurface(surface_ptr)
	if ws.width > 0 && ws.height > 0 {
		wgpu_surface_unconfigure(ws.surface)
	}
	wgpu_render_pipeline_release(ws.present_pipeline)
	wgpu_surface_release(ws.surface)
	c.allocator.free(ws)
}

// wgpu_present_window_surface draws window image `image` of `width` x `height` pixels into the current surface texture
// and presents it. With vsync, getting the surface texture paces the frames.
fn (c &Context) wgpu_present_window_surface(surface_ptr &void, image Image, width int, height int) ! {
	c.wgpu_flush_immediate()
	s := c.wgpu_state()
	ws := &WGPUWindowSurface(surface_ptr)
	slot :: c.image_slot(image)!
	if ws.is_stale || width != ws.width || height != ws.height {
		c.wgpu_configure_window_surface(ws, width, height)
	}
	if ws.width <= 0 || ws.height <= 0 {
		return
	}
	surface_texture := WGPUSurfaceTexture{}
	wgpu_surface_get_current_texture(ws.surface, &surface_texture)
	status :: surface_texture.status
	if status != c_wgpu_surface_texture_success_optimal && status != c_wgpu_surface_texture_success_suboptimal {
		if surface_texture.texture != nil {
			wgpu_texture_release(surface_texture.texture)
		}
		if status == c_wgpu_surface_texture_outdated || status == c_wgpu_surface_texture_lost {
			ws.is_stale = true
			return
		}
		if status == c_wgpu_surface_texture_timeout {
			// the frame is dropped
			return
		}
		return error('gfx: wgpuSurfaceGetCurrentTexture failed (status ${status})'@error)
	}
	view :: wgpu_texture_create_view(surface_texture.texture, nil)
	layout :: wgpu_render_pipeline_get_bind_group_layout(ws.present_pipeline, u32(0))
	entry := WGPUBindGroupEntry{
		binding:     u32(0)
		textureView: slot.wgpu_texture_view
	}
	bind_group_desc := WGPUBindGroupDescriptor{
		layout:     layout
		entryCount: usize(1)
		entries:    &void(&entry)
	}
	bind_group :: wgpu_device_create_bind_group(s.device, &bind_group_desc)
	wgpu_bind_group_layout_release(layout)
	encoder :: wgpu_device_create_command_encoder(s.device, nil)
	color_attachment := WGPURenderPassColorAttachment{
		view:       view
		depthSlice: c_wgpu_depth_slice_undefined
		loadOp:     c_wgpu_load_op_clear
		storeOp:    c_wgpu_store_op_store
	}
	pass_desc := WGPURenderPassDescriptor{
		colorAttachmentCount: usize(1)
		colorAttachments:     &void(&color_attachment)
	}
	pass :: wgpu_command_encoder_begin_render_pass(encoder, &pass_desc)
	wgpu_render_pass_encoder_set_pipeline(pass, ws.present_pipeline)
	wgpu_render_pass_encoder_set_bind_group(pass, u32(0), bind_group, usize(0), nil)
	wgpu_render_pass_encoder_draw(pass, u32(3), u32(1), u32(0), u32(0))
	wgpu_render_pass_encoder_end(pass)
	command_buffer := wgpu_command_encoder_finish(encoder, nil)
	wgpu_queue_submit(s.queue, usize(1), &command_buffer)
	wgpu_surface_present(ws.surface)
	wgpu_command_buffer_release(command_buffer)
	wgpu_render_pass_encoder_release(pass)
	wgpu_command_encoder_release(encoder)
	wgpu_bind_group_release(bind_group)
	wgpu_texture_view_release(view)
	wgpu_texture_release(surface_texture.texture)
	if status == c_wgpu_surface_texture_success_suboptimal {
		ws.is_stale = true
	}
}
