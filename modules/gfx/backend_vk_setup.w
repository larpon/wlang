// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

fn (c &Context) backend_setup() ! {
	vk_state := &VkState{
		@allocator: c.allocator
	}
	app_info := VkApplicationInfo{
		sType:      c_vk_structure_type_application_info
		apiVersion: c_vk_api_version_1_1
	}
	extension_names := [2]&char{}
	extension_count := 0
	$if @os.windows {
		// window swapchains need the surface extensions, offscreen rendering does not
		if c.vk_has_instance_extension('VK_KHR_surface') && c.vk_has_instance_extension('VK_KHR_win32_surface') {
			extension_names[0] = c'VK_KHR_surface'
			extension_names[1] = c'VK_KHR_win32_surface'
			extension_count = 2
		}
	}
	instance_info := VkInstanceCreateInfo{
		sType:                   c_vk_structure_type_instance_create_info
		pApplicationInfo:        &app_info
		enabledExtensionCount:   u32(extension_count)
		ppEnabledExtensionNames: &void(&extension_names[0])
	}
	instance := &void(0)
	if vk_create_instance(&instance_info, nil, &instance) != c_vk_success {
		c.allocator.free(vk_state)
		return error('gfx: vkCreateInstance failed (no Vulkan driver? set VK_ICD_FILENAMES to lavapipe for headless)'@error)
	}
	vk_state.instance = instance
	vk_state.has_win32_surface = extension_count == 2
	// loader rejects handles in vkCreateDevice so all devices are enumerated
	device_count := u32(0)
	vk_enumerate_physical_devices(instance, &device_count, nil)
	if device_count == u32(0) {
		vk_destroy_instance(instance, nil)
		c.allocator.free(vk_state)
		return error('gfx: no Vulkan physical device found'@error)
	}
	if device_count > u32(c_vk_max_physical_devices) {
		device_count = u32(c_vk_max_physical_devices)
	}
	physical_devices := [c_vk_max_physical_devices]&void{}
	enumerate_result :: vk_enumerate_physical_devices(instance, &device_count, &physical_devices[0])
	vk_trace('gfx: vkEnumeratePhysicalDevices res=${enumerate_result} count=${device_count}'@temp)
	for i := 0; i < int(device_count); i++ {
		vk_trace('gfx:   physical device ${i} = ${u64(physical_devices[i])}'@temp)
	}
	// open the best device that can draw, a GPU before software, try the next if driver says no :)
	physical_device := &void(0)
	queue_family := u32(0)
	device := &void(0)
	for rank := c_vk_rank_discrete_gpu; rank >= 0 && device == nil; rank-- {
		for i := 0; i < int(device_count) && device == nil; i++ {
			family :: c.vk_graphics_queue_family(physical_devices[i])
			if family < 0 || c.vk_device_rank(physical_devices[i]) != rank {
				continue
			}
			has_swapchain :: vk_state.has_win32_surface && c.vk_has_device_extension(physical_devices[i], 'VK_KHR_swapchain')
			opened_device :: vk_open_device(physical_devices[i], u32(family), has_swapchain)
			if opened_device != nil {
				physical_device = physical_devices[i]
				queue_family = u32(family)
				device = opened_device
				vk_state.has_swapchain = has_swapchain
			}
		}
	}
	if device == nil {
		vk_destroy_instance(instance, nil)
		c.allocator.free(vk_state)
		return error('gfx: no Vulkan device could be created (${device_count} physical device(s) offered one)'@error)
	}
	vk_state.physical_device = physical_device
	vk_state.queue_family = queue_family
	vk_trace('gfx: using physical device ${u64(physical_device)}, queue family ${queue_family}'@temp)
	vk_get_physical_device_memory_properties(physical_device, &vk_state.memory_properties)
	vk_state.device = device
	queue := &void(0)
	vk_get_device_queue(device, queue_family, u32(0), &queue)
	vk_state.queue = queue
	pool_info := VkCommandPoolCreateInfo{
		sType:            c_vk_structure_type_command_pool_create_info
		flags:            c_vk_command_pool_create_reset_command_buffer
		queueFamilyIndex: queue_family
	}
	command_pool := &void(0)
	if vk_create_command_pool(device, &pool_info, nil, &command_pool) != c_vk_success {
		vk_destroy_device(device, nil)
		vk_destroy_instance(instance, nil)
		c.allocator.free(vk_state)
		return error('gfx: vkCreateCommandPool failed'@error)
	}
	vk_state.command_pool = command_pool
	command_buffer_info := VkCommandBufferAllocateInfo{
		sType:              c_vk_structure_type_command_buffer_allocate_info
		commandPool:        command_pool
		level:              c_vk_command_buffer_level_primary
		commandBufferCount: u32(1)
	}
	command_buffer := &void(0)
	vk_allocate_command_buffers(device, &command_buffer_info, &command_buffer)
	vk_state.command_buffer = command_buffer
	c.backend_state = vk_state
	c.vk_setup_pipeline(vk_state) or {
		return error('gfx: building the Vulkan pipeline failed: ${err.msg()}'@error)
	}
}

// vk_open_device returns a new device of `physical_device` with one queue of `queue_family`, `VK_KHR_swapchain` enabled
// if `has_swapchain`, or `nil`.
fn vk_open_device(physical_device &void, queue_family u32, has_swapchain bool) &void {
	priority := f32(1.0)
	queue_info := VkDeviceQueueCreateInfo{
		sType:            c_vk_structure_type_device_queue_create_info
		queueFamilyIndex: queue_family
		queueCount:       u32(1)
		pQueuePriorities: &priority
	}
	swapchain_extension := c'VK_KHR_swapchain'
	device_info := VkDeviceCreateInfo{
		sType:                   c_vk_structure_type_device_create_info
		queueCreateInfoCount:    u32(1)
		pQueueCreateInfos:       &queue_info
		enabledExtensionCount:   if has_swapchain { u32(1) } else { u32(0) }
		ppEnabledExtensionNames: &void(&swapchain_extension)
	}
	device := &void(0)
	if vk_create_device(physical_device, &device_info, nil, &device) != c_vk_success {
		return nil
	}
	return device
}

// vk_has_instance_extension returns `true` if the Vulkan loader offers instance extension `name`.
fn (c &Context) vk_has_instance_extension(name string) bool {
	count := u32(0)
	vk_enumerate_instance_extension_properties(nil, &count, nil)
	properties := []VkExtensionProperties{len: int(count), @allocator: c.allocator}
	defer {
		properties.free()
	}
	if count == u32(0) {
		return false
	}
	vk_enumerate_instance_extension_properties(nil, &count, &properties[0])
	return vk_extensions_contain(properties, int(count), name)
}

// vk_has_device_extension returns `true` if `physical_device` offers device extension `name`.
fn (c &Context) vk_has_device_extension(physical_device &void, name string) bool {
	count := u32(0)
	vk_enumerate_device_extension_properties(physical_device, nil, &count, nil)
	properties := []VkExtensionProperties{len: int(count), @allocator: c.allocator}
	defer {
		properties.free()
	}
	if count == u32(0) {
		return false
	}
	vk_enumerate_device_extension_properties(physical_device, nil, &count, &properties[0])
	return vk_extensions_contain(properties, int(count), name)
}

fn vk_extensions_contain(properties []VkExtensionProperties, count int, name string) bool {
	for i := 0; i < count; i++ {
		extension_name :: &properties[i].extensionName[0]
		if int(mem.strlen(extension_name)) == int(name.len) && mem.memcmp(extension_name, name.str, isize(name.len)) == 0 {
			return true
		}
	}
	return false
}

// vk_graphics_queue_family returns a graphics queue family index of `physical_device`, or `-1`
fn (c &Context) vk_graphics_queue_family(physical_device &void) int {
	family_count := u32(0)
	vk_get_physical_device_queue_family_properties(physical_device, &family_count, nil)
	if family_count == u32(0) {
		return -1
	}
	if family_count > u32(16) {
		family_count = u32(16)
	}
	family_properties := []VkQueueFamilyProperties{len: int(family_count), @allocator: c.allocator}
	vk_get_physical_device_queue_family_properties(physical_device, &family_count, &family_properties[0])
	family := -1
	for i := 0; i < int(family_count); i++ {
		if (family_properties[i].queueFlags & c_vk_queue_graphics_bit) != u32(0) {
			family = i
			break
		}
	}
	family_properties.free()
	return family
}

// vk_device_rank returns the rank of `physical_device` by its `VkPhysicalDeviceType`, `4` for (discrete) GPU and `0` for software rasterizer.
fn (c &Context) vk_device_rank(physical_device &void) int {
	properties := VkPhysicalDeviceProperties{}
	vk_get_physical_device_properties(physical_device, &properties)
	device_type :: int(properties.deviceType)
	name :: cstring_to_wstring(&properties.deviceName[0], context.temp_allocator)
	vk_trace('gfx:   device ${u64(physical_device)} type ${device_type} "${name}"'@temp)
	if device_type == 2 {
		return 4 // discrete GPU
	}
	if device_type == 1 {
		return 3 // integrated GPU
	}
	if device_type == 3 {
		return 2 // virtual GPU
	}
	if device_type == 0 {
		return 1 // other
	}
	return 0 // CPU, e.g. lavapipe
}

fn (c &Context) backend_shutdown() {
	if c.backend_state == nil {
		return
	}
	vk_state := c.vk_state_of()
	c.vk_shutdown_pipeline(vk_state)
	if vk_state.command_pool != nil {
		vk_destroy_command_pool(vk_state.device, vk_state.command_pool, nil)
	}
	if vk_state.device != nil {
		vk_destroy_device(vk_state.device, nil)
	}
	if vk_state.instance != nil {
		vk_destroy_instance(vk_state.instance, nil)
	}
	vk_state.immediate_vertices.free()
	c.allocator.free(vk_state)
	c.backend_state = nil
}

// find_memory_type returns a memory type index allowed by `type_bits` that has `required_properties`, or `-1`.
fn (s &VkState) find_memory_type(type_bits u32, required_properties u32) int {
	count :: int(s.memory_properties.memoryTypeCount)
	for i := 0; i < count; i++ {
		flags :: s.memory_properties.memoryTypes[i].propertyFlags
		if (type_bits & (u32(1) << u32(i))) != u32(0) && (flags & required_properties) == required_properties {
			return i
		}
	}
	return -1
}

// backend_make_image creates an image
fn (c &Context) backend_make_image(slot &ImageSlot) ! {
	vk_state := c.vk_state_of()
	image_info := VkImageCreateInfo{
		sType:       c_vk_structure_type_image_create_info
		imageType:   c_vk_image_type_2d
		format:      c_vk_format_r8g8b8a8_unorm
		extent:      VkExtent3D{
			width:  u32(slot.desc.width)
			height: u32(slot.desc.height)
			depth:  u32(1)
		}
		mipLevels:   u32(1)
		arrayLayers: u32(1)
		samples:     c_vk_sample_count_1
		tiling:      c_vk_image_tiling_optimal
		usage:       c_vk_image_usage_color_attachment | c_vk_image_usage_transfer_src | c_vk_image_usage_transfer_dst | c_vk_image_usage_sampled | c_vk_image_usage_storage
	}
	image := &void(0)
	if vk_create_image(vk_state.device, &image_info, nil, &image) != c_vk_success {
		return error('gfx: vkCreateImage failed'@error)
	}
	requirements := VkMemoryRequirements{}
	vk_get_image_memory_requirements(vk_state.device, image, &requirements)
	memory_type := vk_state.find_memory_type(requirements.memoryTypeBits, c_vk_memory_property_device_local)
	if memory_type < 0 {
		vk_destroy_image(vk_state.device, image, nil)
		return error('gfx: no device-local memory type for the image'@error)
	}
	alloc_info := VkMemoryAllocateInfo{
		sType:           c_vk_structure_type_memory_allocate_info
		allocationSize:  requirements.size
		memoryTypeIndex: u32(memory_type)
	}
	memory := &void(0)
	if vk_allocate_memory(vk_state.device, &alloc_info, nil, &memory) != c_vk_success {
		vk_destroy_image(vk_state.device, image, nil)
		return error('gfx: vkAllocateMemory (image) failed'@error)
	}
	vk_bind_image_memory(vk_state.device, image, memory, u64(0))
	slot.vk_image = image
	slot.vk_memory = memory
	c.vk_make_image_view(vk_state, slot) or {
		return err
	}

	vk_state.transition_layout(image, c_vk_image_layout_undefined, c_vk_image_layout_general)
	if slot.desc.usage == .render_target {
		if slot.desc.sample_count > 1 {
			c.vk_make_msaa_buffer(vk_state, slot)!
		}
		c.vk_make_depth_buffer(vk_state, slot)!
	}
}

// vk_make_msaa_buffer creates the multisampled color image a pass renders into and resolves into the plain image.
fn (c &Context) vk_make_msaa_buffer(vk_state &VkState, slot &ImageSlot) ! {
	image_info := VkImageCreateInfo{
		sType:       c_vk_structure_type_image_create_info
		imageType:   c_vk_image_type_2d
		format:      c_vk_format_r8g8b8a8_unorm
		extent:      VkExtent3D{
			width:  u32(slot.desc.width)
			height: u32(slot.desc.height)
			depth:  u32(1)
		}
		mipLevels:   u32(1)
		arrayLayers: u32(1)
		samples:     u32(slot.desc.sample_count)
		tiling:      c_vk_image_tiling_optimal
		usage:       c_vk_image_usage_color_attachment | c_vk_image_usage_transfer_dst
	}
	image := &void(0)
	if vk_create_image(vk_state.device, &image_info, nil, &image) != c_vk_success {
		return error('gfx: vkCreateImage failed for the MSAA attachment'@error)
	}
	requirements := VkMemoryRequirements{}
	vk_get_image_memory_requirements(vk_state.device, image, &requirements)
	memory_type := vk_state.find_memory_type(requirements.memoryTypeBits, c_vk_memory_property_device_local)
	if memory_type < 0 {
		vk_destroy_image(vk_state.device, image, nil)
		return error('gfx: no device-local memory type for the MSAA attachment'@error)
	}
	alloc_info := VkMemoryAllocateInfo{
		sType:           c_vk_structure_type_memory_allocate_info
		allocationSize:  requirements.size
		memoryTypeIndex: u32(memory_type)
	}
	memory := &void(0)
	if vk_allocate_memory(vk_state.device, &alloc_info, nil, &memory) != c_vk_success {
		vk_destroy_image(vk_state.device, image, nil)
		return error('gfx: vkAllocateMemory (MSAA attachment) failed'@error)
	}
	vk_bind_image_memory(vk_state.device, image, memory, u64(0))
	slot.vk_msaa_image = image
	slot.vk_msaa_memory = memory
	view_info := VkImageViewCreateInfo{
		sType:            c_vk_structure_type_image_view_create_info
		image:            image
		viewType:         c_vk_image_view_type_2d
		format:           c_vk_format_r8g8b8a8_unorm
		subresourceRange: VkImageSubresourceRange{
			aspectMask: c_vk_image_aspect_color
			levelCount: u32(1)
			layerCount: u32(1)
		}
	}
	view := &void(0)
	if vk_create_image_view(vk_state.device, &view_info, nil, &view) != c_vk_success {
		return error('gfx: vkCreateImageView failed for the MSAA attachment'@error)
	}
	slot.vk_msaa_view = view
	vk_state.transition_layout(image, c_vk_image_layout_undefined, c_vk_image_layout_general)
}

// vk_make_depth_buffer creates depth buffer image.
fn (c &Context) vk_make_depth_buffer(vk_state &VkState, slot &ImageSlot) ! {
	image_info := VkImageCreateInfo{
		sType:       c_vk_structure_type_image_create_info
		imageType:   c_vk_image_type_2d
		format:      c_vk_format_d32_sfloat
		extent:      VkExtent3D{
			width:  u32(slot.desc.width)
			height: u32(slot.desc.height)
			depth:  u32(1)
		}
		mipLevels:   u32(1)
		arrayLayers: u32(1)
		samples:     u32(slot.desc.sample_count)
		tiling:      c_vk_image_tiling_optimal
		usage:       c_vk_image_usage_depth_stencil_attachment | c_vk_image_usage_transfer_dst
	}
	depth_image := &void(0)
	if vk_create_image(vk_state.device, &image_info, nil, &depth_image) != c_vk_success {
		return error('gfx: vkCreateImage failed for the depth buffer'@error)
	}
	requirements := VkMemoryRequirements{}
	vk_get_image_memory_requirements(vk_state.device, depth_image, &requirements)
	memory_type := vk_state.find_memory_type(requirements.memoryTypeBits, c_vk_memory_property_device_local)
	if memory_type < 0 {
		vk_destroy_image(vk_state.device, depth_image, nil)
		return error('gfx: no device-local memory type for the depth buffer'@error)
	}
	alloc_info := VkMemoryAllocateInfo{
		sType:           c_vk_structure_type_memory_allocate_info
		allocationSize:  requirements.size
		memoryTypeIndex: u32(memory_type)
	}
	memory := &void(0)
	if vk_allocate_memory(vk_state.device, &alloc_info, nil, &memory) != c_vk_success {
		vk_destroy_image(vk_state.device, depth_image, nil)
		return error('gfx: vkAllocateMemory (depth buffer) failed'@error)
	}
	vk_bind_image_memory(vk_state.device, depth_image, memory, u64(0))
	slot.vk_depth_image = depth_image
	slot.vk_depth_memory = memory
	view_info := VkImageViewCreateInfo{
		sType:            c_vk_structure_type_image_view_create_info
		image:            depth_image
		viewType:         c_vk_image_view_type_2d
		format:           c_vk_format_d32_sfloat
		subresourceRange: VkImageSubresourceRange{
			aspectMask: c_vk_image_aspect_depth
			levelCount: u32(1)
			layerCount: u32(1)
		}
	}
	depth_view := &void(0)
	if vk_create_image_view(vk_state.device, &view_info, nil, &depth_view) != c_vk_success {
		return error('gfx: vkCreateImageView failed for the depth buffer'@error)
	}
	slot.vk_depth_view = depth_view
	vk_state.transition_aspect_layout(depth_image, c_vk_image_layout_undefined, c_vk_image_layout_general, c_vk_image_aspect_depth)
}

fn (c &Context) backend_discard_image(slot &ImageSlot) {
	vk_state := c.vk_state_of()
	c.vk_discard_image_view(vk_state, slot)
	if slot.vk_image != nil {
		vk_destroy_image(vk_state.device, slot.vk_image, nil)
		slot.vk_image = nil
	}
	if slot.vk_memory != nil {
		vk_free_memory(vk_state.device, slot.vk_memory, nil)
		slot.vk_memory = nil
	}
	if slot.vk_depth_view != nil {
		vk_destroy_image_view(vk_state.device, slot.vk_depth_view, nil)
		slot.vk_depth_view = nil
	}
	if slot.vk_depth_image != nil {
		vk_destroy_image(vk_state.device, slot.vk_depth_image, nil)
		slot.vk_depth_image = nil
	}
	if slot.vk_depth_memory != nil {
		vk_free_memory(vk_state.device, slot.vk_depth_memory, nil)
		slot.vk_depth_memory = nil
	}
	if slot.vk_msaa_view != nil {
		vk_destroy_image_view(vk_state.device, slot.vk_msaa_view, nil)
		slot.vk_msaa_view = nil
	}
	if slot.vk_msaa_image != nil {
		vk_destroy_image(vk_state.device, slot.vk_msaa_image, nil)
		slot.vk_msaa_image = nil
	}
	if slot.vk_msaa_memory != nil {
		vk_free_memory(vk_state.device, slot.vk_msaa_memory, nil)
		slot.vk_msaa_memory = nil
	}
}

fn (s &VkState) transition_layout(image &void, old_layout u32, new_layout u32) {
	s.transition_aspect_layout(image, old_layout, new_layout, c_vk_image_aspect_color)
}

fn (s &VkState) transition_aspect_layout(image &void, old_layout u32, new_layout u32, aspect u32) {
	s.begin_commands()
	barrier := VkImageMemoryBarrier{
		sType:               c_vk_structure_type_image_memory_barrier
		srcAccessMask:       c_vk_access_transfer_write
		dstAccessMask:       c_vk_access_transfer_write | c_vk_access_transfer_read
		oldLayout:           old_layout
		newLayout:           new_layout
		srcQueueFamilyIndex: c_vk_queue_family_ignored
		dstQueueFamilyIndex: c_vk_queue_family_ignored
		image:               image
		subresourceRange:    VkImageSubresourceRange{
			aspectMask: aspect
			levelCount: u32(1)
			layerCount: u32(1)
		}
	}
	vk_cmd_pipeline_barrier(s.command_buffer, c_vk_pipeline_stage_top_of_pipe, c_vk_pipeline_stage_transfer, u32(0), u32(0), nil, u32(0), nil, u32(1), &barrier)
	s.submit_and_wait()
}

fn (s &VkState) begin_commands() {
	vk_reset_command_buffer(s.command_buffer, u32(0))
	begin_info := VkCommandBufferBeginInfo{
		sType: c_vk_structure_type_command_buffer_begin_info
		flags: c_vk_command_buffer_usage_one_time_submit
	}
	vk_begin_command_buffer(s.command_buffer, &begin_info)
}

fn (s &VkState) submit_and_wait() {
	vk_end_command_buffer(s.command_buffer)
	command_buffer :: &VkCommandBuffer_T(s.command_buffer)
	submit_info := VkSubmitInfo{
		sType:              c_vk_structure_type_submit_info
		commandBufferCount: u32(1)
		pCommandBuffers:    &command_buffer
	}
	vk_queue_submit(s.queue, u32(1), &submit_info, nil)
	vk_queue_wait_idle(s.queue)
}

fn (c &Context) backend_begin_pass(slot &ImageSlot, pass Pass) {
	if pass.load != .clear {
		return
	}
	vk_state := c.vk_state_of()
	vk_state.begin_commands()
	color := [4]f32{}
	color[0] = f32(pass.clear_color.r) / 255.0
	color[1] = f32(pass.clear_color.g) / 255.0
	color[2] = f32(pass.clear_color.b) / 255.0
	color[3] = f32(pass.clear_color.a) / 255.0
	color_range := VkImageSubresourceRange{
		aspectMask: c_vk_image_aspect_color
		levelCount: u32(1)
		layerCount: u32(1)
	}
	vk_cmd_clear_color_image(vk_state.command_buffer, slot.vk_image, c_vk_image_layout_general, &color[0], u32(1), &color_range)
	if slot.vk_msaa_image != nil {
		vk_cmd_clear_color_image(vk_state.command_buffer, slot.vk_msaa_image, c_vk_image_layout_general, &color[0], u32(1), &color_range)
	}
	if slot.vk_depth_image != nil {
		depth_value := VkClearDepthStencilValue{
			depth: f32(1.0)
		}
		depth_range := VkImageSubresourceRange{
			aspectMask: c_vk_image_aspect_depth
			levelCount: u32(1)
			layerCount: u32(1)
		}
		vk_cmd_clear_depth_stencil_image(vk_state.command_buffer, slot.vk_depth_image, c_vk_image_layout_general, &depth_value, u32(1), &depth_range)
	}
	vk_state.submit_and_wait()
}

fn (c &Context) backend_commit() {
	c.vk_flush_immediate()
}

fn (c &Context) backend_read_pixels(slot &ImageSlot, dst []u8) ! {
	c.backend_read_region(slot, 0, 0, slot.desc.width, slot.desc.height, dst)!
}

fn (c &Context) backend_read_region(slot &ImageSlot, x int, y int, width int, height int, dst []u8) ! {
	c.vk_flush_immediate()
	vk_state := c.vk_state_of()
	size :: u64(width * height * 4)
	host_buffer :: c.vk_make_host_buffer(vk_state, size, c_vk_buffer_usage_transfer_dst)!
	staging :: host_buffer.buffer
	staging_memory :: host_buffer.memory
	vk_state.begin_commands()
	region := VkBufferImageCopy{
		bufferOffset:      u64(0)
		bufferRowLength:   u32(width)
		bufferImageHeight: u32(height)
		imageSubresource:  VkImageSubresourceLayers{
			aspectMask: c_vk_image_aspect_color
			layerCount: u32(1)
		}
		imageOffset:       VkOffset3D{
			x: x
			y: y
		}
		imageExtent:       VkExtent3D{
			width:  u32(width)
			height: u32(height)
			depth:  u32(1)
		}
	}
	vk_cmd_copy_image_to_buffer(vk_state.command_buffer, slot.vk_image, c_vk_image_layout_general, staging, u32(1), &region)
	vk_state.submit_and_wait()
	mapped := &void(0)
	vk_map_memory(vk_state.device, staging_memory, u64(0), size, u32(0), &mapped)
	mem.memcpy(dst.data, mapped, isize(int(size)))
	vk_unmap_memory(vk_state.device, staging_memory)
	vk_destroy_buffer(vk_state.device, staging, nil)
	vk_free_memory(vk_state.device, staging_memory, nil)
}

fn (c &Context) backend_update_image(slot &ImageSlot, src []u8) ! {
	vk_state := c.vk_state_of()
	size :: u64(slot.desc.width * slot.desc.height * 4)
	host_buffer :: c.vk_make_host_buffer(vk_state, size, c_vk_buffer_usage_transfer_src)!
	staging :: host_buffer.buffer
	staging_memory :: host_buffer.memory
	mapped := &void(0)
	vk_map_memory(vk_state.device, staging_memory, u64(0), size, u32(0), &mapped)
	mem.memcpy(mapped, src.data, isize(int(size)))
	vk_unmap_memory(vk_state.device, staging_memory)
	vk_state.begin_commands()
	region := VkBufferImageCopy{
		bufferRowLength:   u32(slot.desc.width)
		bufferImageHeight: u32(slot.desc.height)
		imageSubresource:  VkImageSubresourceLayers{
			aspectMask: c_vk_image_aspect_color
			layerCount: u32(1)
		}
		imageExtent:       VkExtent3D{
			width:  u32(slot.desc.width)
			height: u32(slot.desc.height)
			depth:  u32(1)
		}
	}
	vk_cmd_copy_buffer_to_image(vk_state.command_buffer, staging, slot.vk_image, c_vk_image_layout_general, u32(1), &region)
	vk_state.submit_and_wait()
	vk_destroy_buffer(vk_state.device, staging, nil)
	vk_free_memory(vk_state.device, staging_memory, nil)
}

fn (c &Context) vk_make_host_buffer(vk_state &VkState, size u64, usage u32) !VkHostBuffer {
	buffer_info := VkBufferCreateInfo{
		sType: c_vk_structure_type_buffer_create_info
		size:  size
		usage: usage
	}
	buffer := &void(0)
	if vk_create_buffer(vk_state.device, &buffer_info, nil, &buffer) != c_vk_success {
		return error('gfx: vkCreateBuffer failed'@error)
	}
	requirements := VkMemoryRequirements{}
	vk_get_buffer_memory_requirements(vk_state.device, buffer, &requirements)
	memory_type := vk_state.find_memory_type(requirements.memoryTypeBits, c_vk_memory_property_host_visible | c_vk_memory_property_host_coherent)
	if memory_type < 0 {
		vk_destroy_buffer(vk_state.device, buffer, nil)
		return error('gfx: no host-visible memory type'@error)
	}
	alloc_info := VkMemoryAllocateInfo{
		sType:           c_vk_structure_type_memory_allocate_info
		allocationSize:  requirements.size
		memoryTypeIndex: u32(memory_type)
	}
	memory := &void(0)
	if vk_allocate_memory(vk_state.device, &alloc_info, nil, &memory) != c_vk_success {
		vk_destroy_buffer(vk_state.device, buffer, nil)
		return error('gfx: vkAllocateMemory (buffer) failed'@error)
	}
	vk_bind_buffer_memory(vk_state.device, buffer, memory, u64(0))
	return VkHostBuffer{
		buffer: buffer
		memory: memory
	}
}

fn (c &Context) backend_make_buffer(slot &BufferSlot) ! {
	vk_state := c.vk_state_of()
	usage_bit :: if slot.desc.usage == .index {
		c_vk_buffer_usage_index_buffer
	} else {
		c_vk_buffer_usage_vertex_buffer
	}

	host_buffer :: c.vk_make_host_buffer(vk_state, u64(slot.desc.size), usage_bit | c_vk_buffer_usage_transfer_dst)!
	slot.vk_buffer = host_buffer.buffer
	slot.vk_memory = host_buffer.memory
	memory :: host_buffer.memory
	if slot.desc.data != nil {
		mapped := &void(0)
		vk_map_memory(vk_state.device, memory, u64(0), u64(slot.desc.size), u32(0), &mapped)
		mem.memcpy(mapped, slot.desc.data, isize(slot.desc.size))
		vk_unmap_memory(vk_state.device, memory)
	}
}

fn (c &Context) backend_discard_buffer(slot &BufferSlot) {
	vk_state :: c.vk_state_of()
	if slot.vk_buffer != nil {
		vk_destroy_buffer(vk_state.device, slot.vk_buffer, nil)
		slot.vk_buffer = nil
	}
	if slot.vk_memory != nil {
		vk_free_memory(vk_state.device, slot.vk_memory, nil)
		slot.vk_memory = nil
	}
}

fn (c &Context) backend_update_buffer(slot &BufferSlot, data &void, size int) {
	vk_state :: c.vk_state_of()
	mapped := &void(0)
	vk_map_memory(vk_state.device, slot.vk_memory, u64(0), u64(size), u32(0), &mapped)
	mem.memcpy(mapped, data, isize(size))
	vk_unmap_memory(vk_state.device, slot.vk_memory)
}
