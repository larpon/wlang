// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

fn (c &Context) backend_setup() ! {
	webgpu_state := &WGPUState{
		@allocator: c.allocator
	}
	instance := wgpu_create_instance(nil)
	if instance == nil {
		c.allocator.free(webgpu_state)
		return error('gfx: wgpuCreateInstance failed (no wgpu-native?)'@error)
	}
	webgpu_state.instance = instance
	adapter := w_wgpu_request_adapter(instance, c_wgpu_backend_type_vulkan)
	if adapter == nil {
		wgpu_instance_release(instance)
		c.allocator.free(webgpu_state)
		return error('gfx: no WebGPU adapter (set VK_ICD_FILENAMES to lavapipe for headless)'@error)
	}
	webgpu_state.adapter = adapter
	device := w_wgpu_request_device(instance, adapter)
	if device == nil {
		wgpu_adapter_release(adapter)
		wgpu_instance_release(instance)
		c.allocator.free(webgpu_state)
		return error('gfx: WebGPU device request failed'@error)
	}
	webgpu_state.device = device
	webgpu_state.queue = wgpu_device_get_queue(device)
	c.backend_state = webgpu_state
	c.wgpu_setup_uniform_buffer(webgpu_state) or {
		return error('gfx: building the WebGPU pipeline failed: ${err.msg()}'@error)
	}
}

fn (c &Context) backend_shutdown() {
	if c.backend_state == nil {
		return
	}
	webgpu_state := c.wgpu_state()
	c.wgpu_shutdown_pipeline(webgpu_state)
	if webgpu_state.queue != nil {
		wgpu_queue_release(webgpu_state.queue)
	}
	if webgpu_state.device != nil {
		wgpu_device_release(webgpu_state.device)
	}
	if webgpu_state.adapter != nil {
		wgpu_adapter_release(webgpu_state.adapter)
	}
	if webgpu_state.instance != nil {
		wgpu_instance_release(webgpu_state.instance)
	}
	webgpu_state.batch_vertices.free()
	c.allocator.free(webgpu_state)
	c.backend_state = nil
}

// wgpu_align256 rounds `byte_count` up to the 256 byte row pitch of WebGPU texture to buffer copies.
fn wgpu_align256(byte_count int) int {
	return ((byte_count + 255) / 256) * 256
}

// backend_make_image creates a texture and its color view, plus MSAA and depth attachments for a render target.
fn (c &Context) backend_make_image(slot &ImageSlot) ! {
	webgpu_state := c.wgpu_state()
	texture_desc := WGPUTextureDescriptor{
		usage:         c_wgpu_texture_usage_copy_src | c_wgpu_texture_usage_copy_dst | c_wgpu_texture_usage_texture_binding | c_wgpu_texture_usage_render_attachment | c_wgpu_texture_usage_storage_binding
		dimension:     c_wgpu_texture_dimension_2d
		size:          WGPUExtent3D{
			width:              u32(slot.desc.width)
			height:             u32(slot.desc.height)
			depthOrArrayLayers: u32(1)
		}
		format:        c_wgpu_format_rgba8unorm
		mipLevelCount: u32(1)
		sampleCount:   u32(1)
	}
	texture := wgpu_device_create_texture(webgpu_state.device, &texture_desc)
	if texture == nil {
		return error('gfx: wgpuDeviceCreateTexture failed'@error)
	}
	slot.wgpu_texture = texture
	view_desc := WGPUTextureViewDescriptor{
		format:          c_wgpu_format_rgba8unorm
		dimension:       c_wgpu_view_dimension_2d
		mipLevelCount:   u32(1)
		arrayLayerCount: u32(1)
		aspect:          c_wgpu_aspect_all
	}
	view := wgpu_texture_create_view(texture, &view_desc)
	if view == nil {
		return error('gfx: wgpuTextureCreateView failed'@error)
	}
	slot.wgpu_texture_view = view
	if slot.desc.usage != .render_target {
		return
	}

	if slot.desc.sample_count > 1 {
		msaa_texture_desc := WGPUTextureDescriptor{
			usage:         c_wgpu_texture_usage_render_attachment
			dimension:     c_wgpu_texture_dimension_2d
			size:          WGPUExtent3D{
				width:              u32(slot.desc.width)
				height:             u32(slot.desc.height)
				depthOrArrayLayers: u32(1)
			}
			format:        c_wgpu_format_rgba8unorm
			mipLevelCount: u32(1)
			sampleCount:   u32(slot.desc.sample_count)
		}
		msaa_texture := wgpu_device_create_texture(webgpu_state.device, &msaa_texture_desc)
		if msaa_texture == nil {
			return error('gfx: wgpuDeviceCreateTexture failed for the MSAA attachment'@error)
		}
		slot.wgpu_msaa_texture = msaa_texture
		msaa_view_desc := WGPUTextureViewDescriptor{
			format:          c_wgpu_format_rgba8unorm
			dimension:       c_wgpu_view_dimension_2d
			mipLevelCount:   u32(1)
			arrayLayerCount: u32(1)
			aspect:          c_wgpu_aspect_all
		}
		msaa_view := wgpu_texture_create_view(msaa_texture, &msaa_view_desc)
		if msaa_view == nil {
			return error('gfx: wgpuTextureCreateView failed for the MSAA attachment'@error)
		}
		slot.wgpu_msaa_view = msaa_view
	}
	// all render targets have depth buffer (WebGPU requires pass and pipeline to match!)
	depth_texture_desc := WGPUTextureDescriptor{
		usage:         c_wgpu_texture_usage_render_attachment
		dimension:     c_wgpu_texture_dimension_2d
		size:          WGPUExtent3D{
			width:              u32(slot.desc.width)
			height:             u32(slot.desc.height)
			depthOrArrayLayers: u32(1)
		}
		format:        c_wgpu_format_depth24plus
		mipLevelCount: u32(1)
		sampleCount:   u32(slot.desc.sample_count)
	}
	depth_texture := wgpu_device_create_texture(webgpu_state.device, &depth_texture_desc)
	if depth_texture == nil {
		return error('gfx: wgpuDeviceCreateTexture failed for the depth buffer'@error)
	}
	slot.wgpu_depth_texture = depth_texture
	depth_view_desc := WGPUTextureViewDescriptor{
		format:          c_wgpu_format_depth24plus
		dimension:       c_wgpu_view_dimension_2d
		mipLevelCount:   u32(1)
		arrayLayerCount: u32(1)
		aspect:          c_wgpu_aspect_all
	}
	depth_view := wgpu_texture_create_view(depth_texture, &depth_view_desc)
	if depth_view == nil {
		return error('gfx: wgpuTextureCreateView failed for the depth buffer'@error)
	}
	slot.wgpu_depth_view = depth_view
}

fn (c &Context) backend_discard_image(slot &ImageSlot) {
	if slot.wgpu_texture_view != nil {
		wgpu_texture_view_release(slot.wgpu_texture_view)
		slot.wgpu_texture_view = nil
	}
	if slot.wgpu_texture != nil {
		wgpu_texture_release(slot.wgpu_texture)
		slot.wgpu_texture = nil
	}
	if slot.wgpu_msaa_view != nil {
		wgpu_texture_view_release(slot.wgpu_msaa_view)
		slot.wgpu_msaa_view = nil
	}
	if slot.wgpu_msaa_texture != nil {
		wgpu_texture_release(slot.wgpu_msaa_texture)
		slot.wgpu_msaa_texture = nil
	}
	if slot.wgpu_depth_view != nil {
		wgpu_texture_view_release(slot.wgpu_depth_view)
		slot.wgpu_depth_view = nil
	}
	if slot.wgpu_depth_texture != nil {
		wgpu_texture_release(slot.wgpu_depth_texture)
		slot.wgpu_depth_texture = nil
	}
}

fn (c &Context) backend_begin_pass(slot &ImageSlot, pass_info Pass) {
	if pass_info.load != .clear {
		return
	}
	webgpu_state := c.wgpu_state()
	encoder := wgpu_device_create_command_encoder(webgpu_state.device, nil)
	color_attachment := WGPURenderPassColorAttachment{
		view:          wgpu_pass_view(slot)
		resolveTarget: wgpu_resolve_target(slot)
		depthSlice:    c_wgpu_depth_slice_undefined
		loadOp:        c_wgpu_load_op_clear
		storeOp:       c_wgpu_store_op_store
		clearValue:    WGPUColor{
			r: f64(pass_info.clear_color.r) / 255.0
			g: f64(pass_info.clear_color.g) / 255.0
			b: f64(pass_info.clear_color.b) / 255.0
			a: f64(pass_info.clear_color.a) / 255.0
		}
	}
	depth_attachment := wgpu_depth_attachment(slot, true)
	pass_desc := WGPURenderPassDescriptor{
		colorAttachmentCount:   usize(1)
		colorAttachments:       &void(&color_attachment)
		depthStencilAttachment: wgpu_depth_attachment_ptr(slot, &depth_attachment)
	}
	pass := wgpu_command_encoder_begin_render_pass(encoder, &pass_desc)
	wgpu_render_pass_encoder_end(pass)
	commands := wgpu_command_encoder_finish(encoder, nil)
	wgpu_queue_submit(webgpu_state.queue, usize(1), &commands)
	wgpu_command_buffer_release(commands)
	wgpu_render_pass_encoder_release(pass)
	wgpu_command_encoder_release(encoder)
}

fn (c &Context) backend_commit() {
	c.wgpu_flush_immediate()
}

fn (c &Context) backend_read_pixels(slot &ImageSlot, dst []u8) ! {
	c.backend_read_region(slot, 0, 0, slot.desc.width, slot.desc.height, dst)!
}

// backend_read_region copies region at `x`,`y` into `dst`.
fn (c &Context) backend_read_region(slot &ImageSlot, x int, y int, w int, h int, dst []u8) ! {
	c.wgpu_flush_immediate()
	webgpu_state := c.wgpu_state()
	// the copy goes through a mappable staging buffer with a 256 byte aligned row pitch
	bytes_per_row :: wgpu_align256(w * 4)
	staging_size :: u64(bytes_per_row * h)
	buffer_desc := WGPUBufferDescriptor{
		usage: c_wgpu_buffer_usage_map_read | c_wgpu_buffer_usage_copy_dst
		size:  staging_size
	}
	staging_buffer := wgpu_device_create_buffer(webgpu_state.device, &buffer_desc)
	if staging_buffer == nil {
		return error('gfx: wgpuDeviceCreateBuffer (staging_buffer) failed'@error)
	}
	encoder := wgpu_device_create_command_encoder(webgpu_state.device, nil)
	copy_src := WGPUTexelCopyTextureInfo{
		texture: slot.wgpu_texture
		origin:  WGPUOrigin3D{
			x: u32(x)
			y: u32(y)
		}
		aspect:  c_wgpu_aspect_all
	}
	copy_dst := WGPUTexelCopyBufferInfo{
		layout: WGPUTexelCopyBufferLayout{
			bytesPerRow:  u32(bytes_per_row)
			rowsPerImage: u32(h)
		}
		buffer: staging_buffer
	}
	extent := WGPUExtent3D{
		width:              u32(w)
		height:             u32(h)
		depthOrArrayLayers: u32(1)
	}
	wgpu_command_encoder_copy_texture_to_buffer(encoder, &copy_src, &copy_dst, &extent)
	commands := wgpu_command_encoder_finish(encoder, nil)
	wgpu_queue_submit(webgpu_state.queue, usize(1), &commands)
	if w_wgpu_buffer_map_read(webgpu_state.instance, webgpu_state.device, staging_buffer, staging_size) != c_wgpu_map_async_success {
		wgpu_command_buffer_release(commands)
		wgpu_command_encoder_release(encoder)
		wgpu_buffer_release(staging_buffer)
		return error('gfx: mapping the WebGPU readback buffer failed'@error)
	}
	mapped_range := wgpu_buffer_get_const_mapped_range(staging_buffer, usize(0), usize(int(staging_size)))
	mapped_bytes := &u8(mapped_range)
	// rows are unpadded into `dst`
	for row := 0; row < h; row++ {
		mem.memcpy(&dst[row * w * 4], &mapped_bytes[row * bytes_per_row], isize(w * 4))
	}
	wgpu_buffer_unmap(staging_buffer)
	wgpu_command_buffer_release(commands)
	wgpu_command_encoder_release(encoder)
	wgpu_buffer_release(staging_buffer)
}

fn (c &Context) backend_update_image(slot &ImageSlot, src []u8) ! {
	webgpu_state := c.wgpu_state()
	dst := WGPUTexelCopyTextureInfo{
		texture: slot.wgpu_texture
		aspect:  c_wgpu_aspect_all
	}
	layout := WGPUTexelCopyBufferLayout{
		bytesPerRow:  u32(slot.desc.width * 4)
		rowsPerImage: u32(slot.desc.height)
	}
	extent := WGPUExtent3D{
		width:              u32(slot.desc.width)
		height:             u32(slot.desc.height)
		depthOrArrayLayers: u32(1)
	}
	wgpu_queue_write_texture(webgpu_state.queue, &dst, src.data, usize(src.len), &layout, &extent)
}

fn (c &Context) backend_make_buffer(slot &BufferSlot) ! {
	webgpu_state := c.wgpu_state()
	usage_bit :: if slot.desc.usage == .index {
		c_wgpu_buffer_usage_index
	} else {
		c_wgpu_buffer_usage_vertex
	}
	buffer_desc := WGPUBufferDescriptor{
		usage: usage_bit | c_wgpu_buffer_usage_copy_dst
		size:  u64(slot.desc.size)
	}
	buffer := wgpu_device_create_buffer(webgpu_state.device, &buffer_desc)
	if buffer == nil {
		return error('gfx: wgpuDeviceCreateBuffer failed'@error)
	}
	slot.wgpu_buffer = buffer
	if slot.desc.data != nil {
		wgpu_queue_write_buffer(webgpu_state.queue, buffer, u64(0), slot.desc.data, usize(slot.desc.size))
	}
}

fn (c &Context) backend_discard_buffer(slot &BufferSlot) {
	if slot.wgpu_buffer != nil {
		wgpu_buffer_release(slot.wgpu_buffer)
		slot.wgpu_buffer = nil
	}
}

fn (c &Context) backend_update_buffer(slot &BufferSlot, data &void, size int) {
	webgpu_state := c.wgpu_state()
	wgpu_queue_write_buffer(webgpu_state.queue, slot.wgpu_buffer, u64(0), data, usize(size))
}
