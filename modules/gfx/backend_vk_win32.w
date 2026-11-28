// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Window presentation of the Vulkan backend on Windows. A window gets a `VkSurfaceKHR` of its `HWND` and a swapchain,
// `present` copies the window image into the next swapchain image on the GPU (`vkCmdBlitImage`, which converts rgba to
// the swapchain format) and queues it for the display. The window image stays an ordinary image, it keeps its content
// between frames and `read_pixels` reads it.

@[foreign: libvulkan; size: 40]
struct VkWin32SurfaceCreateInfoKHR {
	sType     u32
	pNext     &void
	flags     u32
	hinstance &void
	hwnd      &void
}

@[foreign: libvulkan; size: 52]
struct VkSurfaceCapabilitiesKHR {
	minImageCount           u32
	maxImageCount           u32
	currentExtent           VkExtent2D
	minImageExtent          VkExtent2D
	maxImageExtent          VkExtent2D
	maxImageArrayLayers     u32
	supportedTransforms     u32
	currentTransform        u32
	supportedCompositeAlpha u32
	supportedUsageFlags     u32
}

@[foreign: libvulkan; size: 8]
struct VkSurfaceFormatKHR {
	format     u32
	colorSpace u32
}

@[foreign: libvulkan; size: 104]
struct VkSwapchainCreateInfoKHR {
	sType                 u32
	pNext                 &void
	flags                 u32
	surface               &void
	minImageCount         u32
	imageFormat           u32
	imageColorSpace       u32
	imageExtent           VkExtent2D
	imageArrayLayers      u32
	imageUsage            u32
	imageSharingMode      u32
	queueFamilyIndexCount u32
	pQueueFamilyIndices   &u32
	preTransform          u32
	compositeAlpha        u32
	presentMode           u32
	clipped               u32
	oldSwapchain          &void
}

@[foreign: libvulkan; size: 64]
struct VkPresentInfoKHR {
	sType              u32
	pNext              &void
	waitSemaphoreCount u32
	pWaitSemaphores    &void
	swapchainCount     u32
	pSwapchains        &void
	pImageIndices      &u32
	pResults           &int
}

@[foreign: libvulkan; size: 24]
struct VkSemaphoreCreateInfo {
	sType u32
	pNext &void
	flags u32
}

@[foreign: libvulkan; size: 24]
struct VkFenceCreateInfo {
	sType u32
	pNext &void
	flags u32
}

@[foreign: libvulkan; size: 80]
struct VkImageBlit {
	srcSubresource VkImageSubresourceLayers
	srcOffsets     [2]VkOffset3D
	dstSubresource VkImageSubresourceLayers
	dstOffsets     [2]VkOffset3D
}

fn vk_create_win32_surface(instance &void, info &VkWin32SurfaceCreateInfoKHR, allocator &void, surface &&void) int $foreign libvulkan 'vkCreateWin32SurfaceKHR'
fn vk_destroy_surface(instance &void, surface &void, allocator &void) $foreign libvulkan 'vkDestroySurfaceKHR'
fn vk_get_physical_device_surface_support(physical_device &void, queue_family u32, surface &void, is_supported &u32) int $foreign libvulkan 'vkGetPhysicalDeviceSurfaceSupportKHR'
fn vk_get_physical_device_surface_capabilities(physical_device &void, surface &void, capabilities &VkSurfaceCapabilitiesKHR) int $foreign libvulkan 'vkGetPhysicalDeviceSurfaceCapabilitiesKHR'
fn vk_get_physical_device_surface_formats(physical_device &void, surface &void, count &u32, formats &VkSurfaceFormatKHR) int $foreign libvulkan 'vkGetPhysicalDeviceSurfaceFormatsKHR'
fn vk_get_physical_device_surface_present_modes(physical_device &void, surface &void, count &u32, modes &u32) int $foreign libvulkan 'vkGetPhysicalDeviceSurfacePresentModesKHR'
fn vk_create_swapchain(device &void, info &VkSwapchainCreateInfoKHR, allocator &void, swapchain &&void) int $foreign libvulkan 'vkCreateSwapchainKHR'
fn vk_destroy_swapchain(device &void, swapchain &void, allocator &void) $foreign libvulkan 'vkDestroySwapchainKHR'
fn vk_get_swapchain_images(device &void, swapchain &void, count &u32, images &&void) int $foreign libvulkan 'vkGetSwapchainImagesKHR'
fn vk_acquire_next_image(device &void, swapchain &void, timeout u64, semaphore &void, fence &void, image_index &u32) int $foreign libvulkan 'vkAcquireNextImageKHR'
fn vk_queue_present(queue &void, info &VkPresentInfoKHR) int $foreign libvulkan 'vkQueuePresentKHR'
fn vk_create_semaphore(device &void, info &VkSemaphoreCreateInfo, allocator &void, semaphore &&void) int $foreign libvulkan 'vkCreateSemaphore'
fn vk_destroy_semaphore(device &void, semaphore &void, allocator &void) $foreign libvulkan 'vkDestroySemaphore'
fn vk_create_fence(device &void, info &VkFenceCreateInfo, allocator &void, fence &&void) int $foreign libvulkan 'vkCreateFence'
fn vk_destroy_fence(device &void, fence &void, allocator &void) $foreign libvulkan 'vkDestroyFence'
fn vk_wait_for_fences(device &void, count u32, fences &&void, is_wait_all u32, timeout u64) int $foreign libvulkan 'vkWaitForFences'
fn vk_reset_fences(device &void, count u32, fences &&void) int $foreign libvulkan 'vkResetFences'
fn vk_cmd_blit_image(command_buffer &void, src_image &void, src_layout u32, dst_image &void, dst_layout u32, region_count u32, regions &VkImageBlit, filter u32) $foreign libvulkan 'vkCmdBlitImage'
fn vk_device_wait_idle(device &void) int $foreign libvulkan 'vkDeviceWaitIdle'

c_vk_structure_type_win32_surface_create_info :: u32(1000009000)
c_vk_structure_type_swapchain_create_info :: u32(1000001000)
c_vk_structure_type_present_info :: u32(1000001001)
c_vk_structure_type_semaphore_create_info :: u32(9)
c_vk_structure_type_fence_create_info :: u32(8)
c_vk_format_b8g8r8a8_unorm :: u32(44)
c_vk_image_layout_transfer_dst_optimal :: u32(7)
c_vk_image_layout_present_src :: u32(1000001002) // `VK_IMAGE_LAYOUT_PRESENT_SRC_KHR`
c_vk_present_mode_immediate :: u32(0)
c_vk_present_mode_mailbox :: u32(1)
c_vk_present_mode_fifo :: u32(2) // waits for the display, supported by all drivers
c_vk_composite_alpha_opaque :: u32(1)
c_vk_pipeline_stage_bottom_of_pipe :: u32(0x2000)
c_vk_suboptimal :: 1000001003 // `VK_SUBOPTIMAL_KHR`
c_vk_error_out_of_date :: -1000001004 // `VK_ERROR_OUT_OF_DATE_KHR`
c_vk_extent_from_swapchain :: u32(0xFFFFFFFF) // `currentExtent` of a surface whose size the swapchain sets
c_vk_max_swapchain_images :: 8
c_vk_max_swapchain_formats :: 64
c_vk_max_present_modes :: 8

// VkWindowSwapchain is the swapchain of a window. Each swapchain image has a semaphore its copy signals and its
// presentation waits for.
struct VkWindowSwapchain {
	surface     &void // `VkSurfaceKHR` of the window
	swapchain   &void // `nil` while the window has no area
	images      [c_vk_max_swapchain_images]&void
	copy_done   [c_vk_max_swapchain_images]&void // `VkSemaphore`
	image_count int
	acquired    &void // `VkSemaphore` the acquire signals and the copy waits for
	copy_fence  &void // `VkFence` the CPU waits for before the command buffer records again
	format      u32
	width       int // size of the swapchain images
	height      int
	is_vsync    bool
	is_stale    bool // the swapchain is rebuilt before the next present
}

// vk_make_window_swapchain returns a new `VkWindowSwapchain` presenting to window `hwnd` of module `hinstance` with
// `width` x `height` pixels, in step with the display if `is_vsync`. It returns an error if the driver can not present
// to the window, the window then presents CPU copies.
fn (c &Context) vk_make_window_swapchain(hinstance &void, hwnd &void, width int, height int, is_vsync bool) !&void {
	s := c.vk_state_of()
	if !s.has_swapchain {
		return error('gfx: the Vulkan device has no `VK_KHR_swapchain`'@error)
	}
	surface_info := VkWin32SurfaceCreateInfoKHR{
		sType:     c_vk_structure_type_win32_surface_create_info
		hinstance: hinstance
		hwnd:      hwnd
	}
	surface := &void(nil)
	if vk_create_win32_surface(s.instance, &surface_info, nil, &surface) != c_vk_success {
		return error('gfx: vkCreateWin32SurfaceKHR failed'@error)
	}
	is_supported := u32(0)
	vk_get_physical_device_surface_support(s.physical_device, s.queue_family, surface, &is_supported)
	if is_supported == u32(0) {
		vk_destroy_surface(s.instance, surface, nil)
		return error('gfx: the Vulkan queue can not present to the window'@error)
	}
	sc := &VkWindowSwapchain{
		surface:    surface
		width:      width
		height:     height
		is_vsync:   is_vsync
		@allocator: c.allocator
	}
	semaphore_info := VkSemaphoreCreateInfo{
		sType: c_vk_structure_type_semaphore_create_info
	}
	fence_info := VkFenceCreateInfo{
		sType: c_vk_structure_type_fence_create_info
	}
	vk_create_semaphore(s.device, &semaphore_info, nil, &sc.acquired)
	vk_create_fence(s.device, &fence_info, nil, &sc.copy_fence)
	c.vk_build_swapchain(sc, width, height) or {
		c.vk_discard_window_swapchain(sc)
		return err
	}
	return sc
}

// vk_build_swapchain replaces the swapchain of `sc` with one of `width` x `height` pixels, or the surface size if the
// surface has one. A window without area has no swapchain.
fn (c &Context) vk_build_swapchain(sc &VkWindowSwapchain, width int, height int) ! {
	s := c.vk_state_of()
	capabilities := VkSurfaceCapabilitiesKHR{}
	if vk_get_physical_device_surface_capabilities(s.physical_device, sc.surface, &capabilities) != c_vk_success {
		return error('gfx: vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed'@error)
	}
	if (capabilities.supportedUsageFlags & c_vk_image_usage_transfer_dst) == u32(0) {
		return error('gfx: the swapchain images of the window can not be copied into'@error)
	}
	extent := capabilities.currentExtent
	if extent.width == c_vk_extent_from_swapchain {
		extent.width = u32(vk_clamp(width, int(capabilities.minImageExtent.width), int(capabilities.maxImageExtent.width)))
		extent.height = u32(vk_clamp(height, int(capabilities.minImageExtent.height), int(capabilities.maxImageExtent.height)))
	}
	// the old swapchain may still be presenting
	vk_device_wait_idle(s.device)
	old_swapchain :: sc.swapchain
	c.vk_discard_swapchain_semaphores(sc)
	sc.swapchain = nil
	sc.is_stale = false
	if extent.width == u32(0) || extent.height == u32(0) {
		vk_trace('gfx: the window has no area, no swapchain'@temp)
		if old_swapchain != nil {
			vk_destroy_swapchain(s.device, old_swapchain, nil)
		}
		return
	}
	sc.format = c.vk_swapchain_format(sc.surface)
	image_count := capabilities.minImageCount + u32(1)
	if capabilities.maxImageCount > u32(0) && image_count > capabilities.maxImageCount {
		image_count = capabilities.maxImageCount
	}
	if image_count > u32(c_vk_max_swapchain_images) {
		image_count = u32(c_vk_max_swapchain_images)
	}
	swapchain_info := VkSwapchainCreateInfoKHR{
		sType:            c_vk_structure_type_swapchain_create_info
		surface:          sc.surface
		minImageCount:    image_count
		imageFormat:      sc.format
		imageExtent:      extent
		imageArrayLayers: u32(1)
		imageUsage:       c_vk_image_usage_transfer_dst
		preTransform:     capabilities.currentTransform
		compositeAlpha:   c_vk_composite_alpha_opaque
		presentMode:      c.vk_present_mode(sc.surface, sc.is_vsync)
		clipped:          u32(1)
		oldSwapchain:     old_swapchain
	}
	swapchain := &void(nil)
	result :: vk_create_swapchain(s.device, &swapchain_info, nil, &swapchain)
	if old_swapchain != nil {
		vk_destroy_swapchain(s.device, old_swapchain, nil)
	}
	if result != c_vk_success {
		return error('gfx: vkCreateSwapchainKHR failed (${result})'@error)
	}
	count := u32(c_vk_max_swapchain_images)
	vk_get_swapchain_images(s.device, swapchain, &count, &sc.images[0])
	vk_trace('gfx: swapchain ${extent.width}x${extent.height}, format ${sc.format}, present mode ${swapchain_info.presentMode}, ${count} images'@temp)
	sc.swapchain = swapchain
	sc.image_count = int(count)
	sc.width = int(extent.width)
	sc.height = int(extent.height)
	semaphore_info := VkSemaphoreCreateInfo{
		sType: c_vk_structure_type_semaphore_create_info
	}
	for i := 0; i < sc.image_count; i++ {
		vk_create_semaphore(s.device, &semaphore_info, nil, &sc.copy_done[i])
	}
}

fn vk_clamp(value int, low int, high int) int {
	if value < low {
		return low
	}
	if value > high {
		return high
	}
	return value
}

// vk_swapchain_format returns the bgra8 format if `surface` has it, else rgba8 or the first surface format.
fn (c &Context) vk_swapchain_format(surface &void) u32 {
	s :: c.vk_state_of()
	formats := [c_vk_max_swapchain_formats]VkSurfaceFormatKHR{}
	count := u32(c_vk_max_swapchain_formats)
	vk_get_physical_device_surface_formats(s.physical_device, surface, &count, &formats[0])
	for i := 0; i < int(count); i++ {
		if formats[i].format == c_vk_format_b8g8r8a8_unorm {
			return c_vk_format_b8g8r8a8_unorm
		}
	}
	for i := 0; i < int(count); i++ {
		if formats[i].format == c_vk_format_r8g8b8a8_unorm {
			return c_vk_format_r8g8b8a8_unorm
		}
	}
	return if count > u32(0) { formats[0].format } else { c_vk_format_b8g8r8a8_unorm }
}

// vk_present_mode returns FIFO if `is_vsync`, else the mailbox or immediate mode `surface` has, else FIFO.
fn (c &Context) vk_present_mode(surface &void, is_vsync bool) u32 {
	if is_vsync {
		return c_vk_present_mode_fifo
	}
	s :: c.vk_state_of()
	modes := [c_vk_max_present_modes]u32{}
	count := u32(c_vk_max_present_modes)
	vk_get_physical_device_surface_present_modes(s.physical_device, surface, &count, &modes[0])
	preferred_modes := [2]u32{c_vk_present_mode_mailbox, c_vk_present_mode_immediate}
	for preferred in preferred_modes {
		for i := 0; i < int(count); i++ {
			if modes[i] == preferred {
				return preferred
			}
		}
	}
	return c_vk_present_mode_fifo
}

fn (c &Context) vk_discard_swapchain_semaphores(sc &VkWindowSwapchain) {
	s :: c.vk_state_of()
	for i := 0; i < sc.image_count; i++ {
		if sc.copy_done[i] != nil {
			vk_destroy_semaphore(s.device, sc.copy_done[i], nil)
			sc.copy_done[i] = nil
		}
	}
	sc.image_count = 0
}

fn (c &Context) vk_discard_window_swapchain(swapchain_ptr &void) {
	s := c.vk_state_of()
	sc := &VkWindowSwapchain(swapchain_ptr)
	vk_device_wait_idle(s.device)
	c.vk_discard_swapchain_semaphores(sc)
	if sc.swapchain != nil {
		vk_destroy_swapchain(s.device, sc.swapchain, nil)
	}
	if sc.copy_fence != nil {
		vk_destroy_fence(s.device, sc.copy_fence, nil)
	}
	if sc.acquired != nil {
		vk_destroy_semaphore(s.device, sc.acquired, nil)
	}
	vk_destroy_surface(s.instance, sc.surface, nil)
	c.allocator.free(sc)
}

// vk_set_window_swapchain_vsync rebuilds the swapchain with the present mode of `is_vsync` before the next present.
fn (c &Context) vk_set_window_swapchain_vsync(swapchain_ptr &void, is_vsync bool) {
	sc := &VkWindowSwapchain(swapchain_ptr)
	if sc.is_vsync != is_vsync {
		sc.is_vsync = is_vsync
		sc.is_stale = true
	}
}

// vk_present_window_swapchain copies window image `image` of `width` x `height` pixels into the next swapchain image
// and queues it for the display. The CPU waits for the copy only, with vsync the acquire paces the frames.
fn (c &Context) vk_present_window_swapchain(swapchain_ptr &void, image Image, width int, height int) ! {
	c.vk_flush_immediate()
	s := c.vk_state_of()
	sc := &VkWindowSwapchain(swapchain_ptr)
	slot :: c.image_slot(image)!
	if sc.is_stale || sc.swapchain == nil || width != sc.width || height != sc.height {
		c.vk_build_swapchain(sc, width, height)!
	}
	if sc.swapchain == nil {
		return
	}
	image_index := u32(0)
	acquire_result :: vk_acquire_next_image(s.device, sc.swapchain, ~u64(0), sc.acquired, nil, &image_index)
	if acquire_result != c_vk_success {
		vk_trace('gfx: vkAcquireNextImageKHR returned ${acquire_result}'@temp)
	}
	if acquire_result == c_vk_error_out_of_date {
		sc.is_stale = true
		return
	}
	if acquire_result != c_vk_success && acquire_result != c_vk_suboptimal {
		return error('gfx: vkAcquireNextImageKHR failed (${acquire_result})'@error)
	}
	target :: sc.images[image_index]
	s.begin_commands()
	c.vk_record_swapchain_barrier(target, c_vk_image_layout_undefined, c_vk_image_layout_transfer_dst_optimal, u32(0), c_vk_access_transfer_write)
	region := VkImageBlit{
		srcSubresource: VkImageSubresourceLayers{
			aspectMask: c_vk_image_aspect_color
			layerCount: u32(1)
		}
		dstSubresource: VkImageSubresourceLayers{
			aspectMask: c_vk_image_aspect_color
			layerCount: u32(1)
		}
	}
	region.srcOffsets[1] = VkOffset3D{
		x: slot.desc.width
		y: slot.desc.height
		z: 1
	}
	region.dstOffsets[1] = VkOffset3D{
		x: sc.width
		y: sc.height
		z: 1
	}
	vk_cmd_blit_image(s.command_buffer, slot.vk_image, c_vk_image_layout_general, target, c_vk_image_layout_transfer_dst_optimal, u32(1), &region, c_vk_filter_nearest)
	c.vk_record_swapchain_barrier(target, c_vk_image_layout_transfer_dst_optimal, c_vk_image_layout_present_src, c_vk_access_transfer_write, u32(0))
	vk_end_command_buffer(s.command_buffer)
	command_buffer :: &VkCommandBuffer_T(s.command_buffer)
	wait_stage := c_vk_pipeline_stage_transfer
	submit_info := VkSubmitInfo{
		sType:                c_vk_structure_type_submit_info
		waitSemaphoreCount:   u32(1)
		pWaitSemaphores:      &void(&sc.acquired)
		pWaitDstStageMask:    &void(&wait_stage)
		commandBufferCount:   u32(1)
		pCommandBuffers:      &command_buffer
		signalSemaphoreCount: u32(1)
		pSignalSemaphores:    &void(&sc.copy_done[image_index])
	}
	vk_queue_submit(s.queue, u32(1), &submit_info, sc.copy_fence)
	// the window image and the command buffer are free for the next frame after the copy
	vk_wait_for_fences(s.device, u32(1), &sc.copy_fence, u32(1), ~u64(0))
	vk_reset_fences(s.device, u32(1), &sc.copy_fence)
	present_info := VkPresentInfoKHR{
		sType:              c_vk_structure_type_present_info
		waitSemaphoreCount: u32(1)
		pWaitSemaphores:    &void(&sc.copy_done[image_index])
		swapchainCount:     u32(1)
		pSwapchains:        &void(&sc.swapchain)
		pImageIndices:      &image_index
	}
	present_result :: vk_queue_present(s.queue, &present_info)
	if present_result == c_vk_error_out_of_date || present_result == c_vk_suboptimal {
		sc.is_stale = true
	} else if present_result != c_vk_success {
		return error('gfx: vkQueuePresentKHR failed (${present_result})'@error)
	}
}

fn (c &Context) vk_record_swapchain_barrier(image &void, old_layout u32, new_layout u32, src_access u32, dst_access u32) {
	s :: c.vk_state_of()
	barrier := VkImageMemoryBarrier{
		sType:               c_vk_structure_type_image_memory_barrier
		srcAccessMask:       src_access
		dstAccessMask:       dst_access
		oldLayout:           old_layout
		newLayout:           new_layout
		srcQueueFamilyIndex: c_vk_queue_family_ignored
		dstQueueFamilyIndex: c_vk_queue_family_ignored
		image:               image
		subresourceRange:    VkImageSubresourceRange{
			aspectMask: c_vk_image_aspect_color
			levelCount: u32(1)
			layerCount: u32(1)
		}
	}
	vk_cmd_pipeline_barrier(s.command_buffer, c_vk_pipeline_stage_transfer, c_vk_pipeline_stage_transfer, u32(0), u32(0), nil, u32(0), nil, u32(1), &barrier)
}
