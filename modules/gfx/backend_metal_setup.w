// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

fn (c &Context) backend_setup() ! {
	objc :: objc_load(c.allocator)!
	// macOS has a default Metal device only in a process with CoreGraphics
	objc_open_library(c_mtl_core_graphics_path)!
	metal :: objc_open_library(c_mtl_metal_path)!
	create_device :: MetalCreateDeviceFn(objc_symbol(metal, 'MTLCreateSystemDefaultDevice')!)
	device := create_device()
	if device == nil {
		device = mtl_first_device(&objc, metal)!
	}
	m := &MetalState{
		objc:         objc
		device:       device
		pass_buffers: []&void{@allocator: c.allocator}
		@allocator:   c.allocator
	}
	o := &m.objc
	pool :: o.pool_push()
	m.queue = o.send(device, o.sel('newCommandQueue'))
	pipeline_descriptor_class :: o.class_of('MTLRenderPipelineDescriptor')
	m.has_raster_sample_count = (o.get_u64_of_ptr(pipeline_descriptor_class, o.sel('instancesRespondToSelector:'), o.sel('setRasterSampleCount:')) & u64(0xff)) != u64(0)
	m.white_texture = m.make_texture(1, 1, 1, c_mtl_pixel_format_rgba8, c_mtl_texture_usage_shader_read, c_mtl_storage_mode_managed)
	if m.white_texture != nil {
		white_pixel := [4]u8{255, 255, 255, 255}
		m.replace_region(m.white_texture, 1, 1, &white_pixel[0])
	}
	o.pool_pop(pool)
	if m.queue == nil || m.white_texture == nil {
		m.release(m.white_texture)
		m.release(m.queue)
		m.release(device)
		m.pass_buffers.free()
		c.allocator.free(m)
		return error('gfx: creating the Metal command queue failed'@error)
	}
	c.backend_state = m
}

// mtl_first_device returns the first device of `MTLCopyAllDevices`, retained, for a process without a default device.
fn mtl_first_device(o &ObjC, metal &void) !&void {
	copy_all_devices :: MetalCopyAllDevicesFn(objc_symbol(metal, 'MTLCopyAllDevices')!)
	devices :: copy_all_devices()
	if devices == nil {
		return error('gfx: MTLCopyAllDevices found no Metal device'@error)
	}
	device := &void(nil)
	if o.get_u64(devices, o.sel('count')) > u64(0) {
		device = o.send(o.send_u64(devices, o.sel('objectAtIndex:'), 0), o.sel('retain'))
	}
	o.send(devices, o.sel('release'))
	if device == nil {
		return error('gfx: MTLCreateSystemDefaultDevice and MTLCopyAllDevices found no Metal device'@error)
	}
	return device
}

fn (c &Context) backend_shutdown() {
	if c.backend_state == nil {
		return
	}
	m := c.mtl_state()
	m.wait_for_gpu()
	m.release(m.present_pipeline)
	for i := 0; i < c_mtl_depth_state_count; i++ {
		m.release(m.depth_states[i])
	}
	for i := 0; i < c_mtl_sampler_state_count; i++ {
		m.release(m.sampler_states[i])
	}
	m.release(m.geometry_pipeline)
	m.release(m.white_texture)
	m.release(m.queue)
	m.release(m.device)
	m.pass_buffers.free()
	c.allocator.free(m)
	c.backend_state = nil
}

fn (m &MetalState) release(object &void) {
	if object != nil {
		m.objc.send(object, m.objc.sel('release'))
	}
}

// commit commits `command_buffer` without waiting for it, as the last command buffer of the queue.
fn (m &MetalState) commit(command_buffer &void) {
	o :: &m.objc
	o.send(command_buffer, o.sel('commit'))
	m.release(m.last_command_buffer)
	m.last_command_buffer = o.send(command_buffer, o.sel('retain'))
}

// wait_for_gpu waits until the GPU has run all committed command buffers.
fn (m &MetalState) wait_for_gpu() {
	if m.last_command_buffer == nil {
		return
	}
	m.objc.send(m.last_command_buffer, m.objc.sel('waitUntilCompleted'))
	m.release(m.last_command_buffer)
	m.last_command_buffer = nil
}

// make_texture returns a new 2D `MTLTexture`, or `nil`. It needs an autorelease pool.
fn (m &MetalState) make_texture(width int, height int, sample_count int, pixel_format u64, usage u64, storage_mode u64) &void {
	o := &m.objc
	descriptor :: o.send_texture_desc(o.class_of('MTLTextureDescriptor'), o.sel('texture2DDescriptorWithPixelFormat:width:height:mipmapped:'), pixel_format, u64(width), u64(height), i8(0))
	if sample_count > 1 {
		o.send_u64(descriptor, o.sel('setTextureType:'), c_mtl_texture_type_2d_multisample)
		o.send_u64(descriptor, o.sel('setSampleCount:'), u64(sample_count))
	}
	o.send_u64(descriptor, o.sel('setUsage:'), usage)
	o.send_u64(descriptor, o.sel('setStorageMode:'), storage_mode)
	return o.send_ptr(m.device, o.sel('newTextureWithDescriptor:'), descriptor)
}

// replace_region uploads top-down rgba8 `pixels` of `width` x `height` into the top left of `texture`. It needs an
// autorelease pool.
fn (m &MetalState) replace_region(texture &void, width int, height int, pixels &u8) {
	region := MetalRegion{
		width:  u64(width)
		height: u64(height)
		depth:  1
	}
	level := u64(0)
	bytes := &void(pixels)
	bytes_per_row := u64(width * 4)
	args := [c_objc_invoke_args_max]&void{&void(&region), &void(&level), &void(&bytes), &void(&bytes_per_row)}
	m.objc.invoke(texture, 'replaceRegion:mipmapLevel:withBytes:bytesPerRow:', args, 4)
}

// backend_make_image creates a managed rgba8 texture, plus a depth texture for a render target.
// An MSAA render target renders into a multisampled color texture, `backend_end_pass` resolves it.
fn (c &Context) backend_make_image(slot &ImageSlot) ! {
	m := c.mtl_state()
	o := &m.objc
	sample_count :: slot.desc.sample_count
	if sample_count > 1
		&& (o.get_u64_of_u64(m.device, o.sel('supportsTextureSampleCount:'), u64(sample_count)) & u64(0xff)) == u64(0) {
		return error('gfx: the Metal device does not support ${sample_count} samples'@error)
	}
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	width :: slot.desc.width
	height :: slot.desc.height
	// shader writes are the image stores of `dispatch`
	slot.mtl_texture = m.make_texture(width, height, 1, c_mtl_pixel_format_rgba8, c_mtl_texture_usage_shader_read | c_mtl_texture_usage_shader_write | c_mtl_texture_usage_render_target, c_mtl_storage_mode_managed)
	if slot.mtl_texture == nil {
		return error('gfx: creating a ${width}x${height} Metal texture failed'@error)
	}
	if slot.desc.usage != .render_target {
		return
	}
	if sample_count > 1 {
		slot.mtl_msaa_texture = m.make_texture(width, height, sample_count, c_mtl_pixel_format_rgba8, c_mtl_texture_usage_render_target, c_mtl_storage_mode_private)
		if slot.mtl_msaa_texture == nil {
			c.backend_discard_image(slot)
			return error('gfx: creating a ${width}x${height} Metal texture with ${sample_count} samples failed'@error)
		}
	}
	slot.mtl_depth_texture = m.make_texture(width, height, sample_count, c_mtl_pixel_format_depth32, c_mtl_texture_usage_render_target, c_mtl_storage_mode_private)
	if slot.mtl_depth_texture == nil {
		c.backend_discard_image(slot)
		return error('gfx: creating a ${width}x${height} Metal depth texture failed'@error)
	}
}

fn (c &Context) backend_discard_image(slot &ImageSlot) {
	m :: c.mtl_state()
	m.release(slot.mtl_depth_texture)
	m.release(slot.mtl_msaa_texture)
	m.release(slot.mtl_texture)
	slot.mtl_depth_texture = nil
	slot.mtl_msaa_texture = nil
	slot.mtl_texture = nil
}

// backend_update_image uploads top-down rgba8 `src` into the texture.
fn (c &Context) backend_update_image(slot &ImageSlot, src []u8) ! {
	m :: c.mtl_state()
	m.wait_for_gpu()
	pool :: m.objc.pool_push()
	m.replace_region(slot.mtl_texture, slot.desc.width, slot.desc.height, &u8(src.data))
	m.objc.pool_pop(pool)
}

fn (c &Context) backend_read_pixels(slot &ImageSlot, dst []u8) ! {
	c.backend_read_region(slot, 0, 0, slot.desc.width, slot.desc.height, dst)!
}

// backend_read_region reads the `width` x `height` region at `x`,`y` back into `dst`.
fn (c &Context) backend_read_region(slot &ImageSlot, x int, y int, width int, height int, dst []u8) ! {
	m := c.mtl_state()
	o := &m.objc
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}

	// the CPU copy of a managed texture has the GPU writes after `synchronizeResource:`
	command_buffer :: o.send(m.queue, o.sel('commandBuffer'))
	blit_encoder :: o.send(command_buffer, o.sel('blitCommandEncoder'))
	o.send_ptr(blit_encoder, o.sel('synchronizeResource:'), slot.mtl_texture)
	o.send(blit_encoder, o.sel('endEncoding'))
	// the queue runs the passes rendering the image before the synchronization
	o.send(command_buffer, o.sel('commit'))
	o.send(command_buffer, o.sel('waitUntilCompleted'))
	m.wait_for_gpu()
	if o.get_u64(command_buffer, o.sel('status')) == c_mtl_command_buffer_status_error {
		return error('gfx: synchronizing the Metal texture failed'@error)
	}
	bytes := dst.data
	bytes_per_row := u64(width * 4)
	region := MetalRegion{
		x:      u64(x)
		y:      u64(y)
		width:  u64(width)
		height: u64(height)
		depth:  1
	}
	level := u64(0)
	args := [c_objc_invoke_args_max]&void{&void(&bytes), &void(&bytes_per_row), &void(&region), &void(&level)}
	o.invoke(slot.mtl_texture, 'getBytes:bytesPerRow:fromRegion:mipmapLevel:', args, 4)
}

// backend_begin_pass starts the command buffer and render encoder of the pass. A dynamic image gets its depth texture
// on its first pass.
fn (c &Context) backend_begin_pass(slot &ImageSlot, pass Pass) {
	m := c.mtl_state()
	o := &m.objc
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	if slot.mtl_depth_texture == nil {
		slot.mtl_depth_texture = m.make_texture(slot.desc.width, slot.desc.height, 1, c_mtl_pixel_format_depth32, c_mtl_texture_usage_render_target, c_mtl_storage_mode_private)
	}
	descriptor :: o.send(o.class_of('MTLRenderPassDescriptor'), o.sel('renderPassDescriptor'))
	color :: o.send_u64(o.send(descriptor, o.sel('colorAttachments')), o.sel('objectAtIndexedSubscript:'), 0)
	if slot.mtl_msaa_texture != nil {
		// the samples are kept for a later pass loading them
		o.send_ptr(color, o.sel('setTexture:'), slot.mtl_msaa_texture)
		o.send_ptr(color, o.sel('setResolveTexture:'), slot.mtl_texture)
		o.send_u64(color, o.sel('setStoreAction:'), c_mtl_store_action_store_and_resolve)
	} else {
		o.send_ptr(color, o.sel('setTexture:'), slot.mtl_texture)
		o.send_u64(color, o.sel('setStoreAction:'), c_mtl_store_action_store)
	}
	load_action :: if pass.load == .clear { c_mtl_load_action_clear } else { c_mtl_load_action_load }
	o.send_u64(color, o.sel('setLoadAction:'), load_action)
	if pass.load == .clear {
		clear_color := MetalClearColor{
			red:   f64(pass.clear_color.r) / 255.0
			green: f64(pass.clear_color.g) / 255.0
			blue:  f64(pass.clear_color.b) / 255.0
			alpha: f64(pass.clear_color.a) / 255.0
		}
		args := [c_objc_invoke_args_max]&void{&void(&clear_color)}
		o.invoke(color, 'setClearColor:', args, 1)
	}
	depth :: o.send(descriptor, o.sel('depthAttachment'))
	o.send_ptr(depth, o.sel('setTexture:'), slot.mtl_depth_texture)
	o.send_u64(depth, o.sel('setLoadAction:'), load_action)
	o.send_f64(depth, o.sel('setClearDepth:'), 1.0)
	o.send_u64(depth, o.sel('setStoreAction:'), c_mtl_store_action_store)
	m.command_buffer = o.send(o.send(m.queue, o.sel('commandBuffer')), o.sel('retain'))
	m.encoder = o.send(o.send_ptr(m.command_buffer, o.sel('renderCommandEncoderWithDescriptor:'), descriptor), o.sel('retain'))
}

// backend_end_pass ends the render encoder and commits the command buffer of the pass, which resolves MSAA samples,
// without waiting for it.
fn (c &Context) backend_end_pass() {
	m := c.mtl_state()
	o := &m.objc
	if m.encoder == nil {
		return
	}
	o.send(m.encoder, o.sel('endEncoding'))
	m.commit(m.command_buffer)
	m.release(m.encoder)
	m.release(m.command_buffer)
	m.encoder = nil
	m.command_buffer = nil
	for buffer in m.pass_buffers {
		m.release(buffer)
	}
	m.pass_buffers.clear()
}

// backend_commit does nothing, `backend_end_pass` commits each pass.
fn (c &Context) backend_commit() {}

fn (c &Context) backend_make_buffer(slot &BufferSlot) ! {
	m :: c.mtl_state()
	o :: &m.objc
	size :: u64(slot.desc.size)
	buffer :: if slot.desc.data != nil {
		o.send_ptr_u64_u64(m.device, o.sel('newBufferWithBytes:length:options:'), slot.desc.data, size, c_mtl_resource_storage_mode_shared)
	} else {
		o.send_u64_u64(m.device, o.sel('newBufferWithLength:options:'), size, c_mtl_resource_storage_mode_shared)
	}
	if buffer == nil {
		return error('gfx: creating a ${size} byte Metal buffer failed'@error)
	}
	slot.mtl_buffer = buffer
}

// backend_update_buffer copies `size` bytes of `data` into the shared memory of the buffer, after the GPU is done
// with it.
fn (c &Context) backend_update_buffer(slot &BufferSlot, data &void, size int) {
	m :: c.mtl_state()
	m.wait_for_gpu()
	contents :: m.objc.send(slot.mtl_buffer, m.objc.sel('contents'))
	mem.memcpy(contents, data, isize(size))
}

fn (c &Context) backend_discard_buffer(slot &BufferSlot) {
	c.mtl_state().release(slot.mtl_buffer)
	slot.mtl_buffer = nil
}

// backend_make_shader compiles WSL source of shader, the pipelines of a fragment shader translate it to MSL.
// `backend_dispatch` translates compute shaders.
fn (c &Context) backend_make_shader(slot &ShaderSlot) ! {
	if slot.desc.source == '' {
		return
	}
	program :: compile_shader(slot.desc.source, c.allocator)
	if !program.valid {
		return error('gfx: shader compile failed: ${program.err}'@error)
	}
	slot.program = program
}

fn (c &Context) backend_discard_shader(slot &ShaderSlot) {
	if slot.program.valid {
		program_free(&slot.program)
		slot.program.valid = false
	}
}

fn (c &Context) backend_discard_pipeline(slot &PipelineSlot) {
	m :: c.mtl_state()
	m.release(slot.mtl_pipeline)
	m.release(slot.mtl_textured_pipeline)
	slot.mtl_pipeline = nil
	slot.mtl_textured_pipeline = nil
}
