// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$if @os.windows {
	libvulkan :: $system_library 'vulkan-1'

	$c libvulkan {
		// declares the Win32 surface of `backend_vk_win32.w`
		#define VK_USE_PLATFORM_WIN32_KHR
		#include <vulkan/vulkan.h>
		$flag .ld -lvulkan-1
	}
} $else {
	libvulkan :: $system_library 'libvulkan'

	$c libvulkan {
		#include <vulkan/vulkan.h>
		$flag .ld -lvulkan
	}
}

// Vulkan backend for `-d gfx_backend=vulkan`. Can render headless, can only be built with C backend.

@[foreign: libvulkan; size: 48]
struct VkApplicationInfo {
	sType              u32
	pNext              &void
	pApplicationName   &char
	applicationVersion u32
	pEngineName        &char
	engineVersion      u32
	apiVersion         u32
}

@[foreign: libvulkan; size: 64]
struct VkInstanceCreateInfo {
	sType                   u32
	pNext                   &void
	flags                   u32
	pApplicationInfo        &VkApplicationInfo
	enabledLayerCount       u32
	ppEnabledLayerNames     &void
	enabledExtensionCount   u32
	ppEnabledExtensionNames &void
}

@[foreign: libvulkan; size: 40]
struct VkDeviceQueueCreateInfo {
	sType            u32
	pNext            &void
	flags            u32
	queueFamilyIndex u32
	queueCount       u32
	pQueuePriorities &f32
}

@[foreign: libvulkan; size: 72]
struct VkDeviceCreateInfo {
	sType                   u32
	pNext                   &void
	flags                   u32
	queueCreateInfoCount    u32
	pQueueCreateInfos       &VkDeviceQueueCreateInfo
	enabledLayerCount       u32
	ppEnabledLayerNames     &void
	enabledExtensionCount   u32
	ppEnabledExtensionNames &void
}

@[foreign: libvulkan; size: 260]
struct VkExtensionProperties {
	extensionName [256]u8
	specVersion   u32
}

@[foreign: libvulkan; size: 12]
struct VkExtent3D {
	width  u32
	height u32
	depth  u32
}

@[foreign: libvulkan; size: 24]
struct VkQueueFamilyProperties {
	queueFlags u32
	queueCount u32
}

@[foreign: libvulkan; size: 88]
struct VkImageCreateInfo {
	sType       u32
	pNext       &void
	flags       u32
	imageType   u32
	format      u32
	extent      VkExtent3D
	mipLevels   u32
	arrayLayers u32
	samples     u32
	tiling      u32
	usage       u32
}

@[foreign: libvulkan; size: 24]
struct VkMemoryRequirements {
	size           u64
	alignment      u64
	memoryTypeBits u32
}

@[foreign: libvulkan; size: 32]
struct VkMemoryAllocateInfo {
	sType           u32
	pNext           &void
	allocationSize  u64
	memoryTypeIndex u32
}

@[foreign: libvulkan; size: 24]
struct VkCommandPoolCreateInfo {
	sType            u32
	pNext            &void
	flags            u32
	queueFamilyIndex u32
}

@[foreign: libvulkan; size: 32]
struct VkCommandBufferAllocateInfo {
	sType              u32
	pNext              &void
	commandPool        &void
	level              u32
	commandBufferCount u32
}

@[foreign: libvulkan; size: 32]
struct VkCommandBufferBeginInfo {
	sType u32
	pNext &void
	flags u32
}

@[foreign: libvulkan; size: 20]
struct VkImageSubresourceRange {
	aspectMask     u32
	baseMipLevel   u32
	levelCount     u32
	baseArrayLayer u32
	layerCount     u32
}

@[foreign: libvulkan; size: 72]
struct VkImageMemoryBarrier {
	sType               u32
	pNext               &void
	srcAccessMask       u32
	dstAccessMask       u32
	oldLayout           u32
	newLayout           u32
	srcQueueFamilyIndex u32
	dstQueueFamilyIndex u32
	image               &void
	subresourceRange    VkImageSubresourceRange
}

// VkCommandBuffer_T is the opaque C type of a `VkCommandBuffer` handle.
@[foreign: libvulkan]
struct VkCommandBuffer_T {}

@[foreign: libvulkan; size: 72]
struct VkSubmitInfo {
	sType                u32
	pNext                &void
	waitSemaphoreCount   u32
	pWaitSemaphores      &void
	pWaitDstStageMask    &void
	commandBufferCount   u32
	pCommandBuffers      &&VkCommandBuffer_T
	signalSemaphoreCount u32
	pSignalSemaphores    &void
}

@[foreign: libvulkan; size: 12]
struct VkImageSubresource {
	aspectMask u32
	mipLevel   u32
	arrayLayer u32
}

@[foreign: libvulkan; size: 40]
struct VkSubresourceLayout {
	offset   u64
	size     u64
	rowPitch u64
}

@[foreign: libvulkan; size: 56]
struct VkBufferCreateInfo {
	sType u32
	pNext &void
	flags u32
	size  u64
	usage u32
}

@[foreign: libvulkan; size: 16]
struct VkImageSubresourceLayers {
	aspectMask     u32
	mipLevel       u32
	baseArrayLayer u32
	layerCount     u32
}

@[foreign: libvulkan; size: 12]
struct VkOffset3D {
	x int
	y int
	z int
}

@[foreign: libvulkan; size: 56]
struct VkBufferImageCopy {
	bufferOffset      u64
	bufferRowLength   u32
	bufferImageHeight u32
	imageSubresource  VkImageSubresourceLayers
	imageOffset       VkOffset3D
	imageExtent       VkExtent3D
}

@[foreign: libvulkan; size: 8]
struct VkMemoryType {
	propertyFlags u32
	heapIndex     u32
}

@[foreign: libvulkan; size: 520; align: 8]
struct VkPhysicalDeviceMemoryProperties {
	memoryTypeCount u32
	memoryTypes     [32]VkMemoryType
}

@[foreign: libvulkan; size: 824]
struct VkPhysicalDeviceProperties {
	apiVersion    u32
	driverVersion u32
	vendorID      u32
	deviceID      u32
	deviceType    u32
	deviceName    [256]u8
}

// --- Draw path structs ---

@[foreign: libvulkan; size: 48]
struct VkPipelineShaderStageCreateInfo {
	sType  u32
	pNext  &void
	flags  u32
	stage  u32
	module &void
	pName  &char
}

@[foreign: libvulkan; size: 12]
struct VkVertexInputBindingDescription {
	binding   u32
	stride    u32
	inputRate u32
}

@[foreign: libvulkan; size: 16]
struct VkVertexInputAttributeDescription {
	location u32
	binding  u32
	format   u32
	offset   u32
}

@[foreign: libvulkan; size: 48]
struct VkPipelineVertexInputStateCreateInfo {
	sType                           u32
	pNext                           &void
	flags                           u32
	vertexBindingDescriptionCount   u32
	pVertexBindingDescriptions      &void
	vertexAttributeDescriptionCount u32
	pVertexAttributeDescriptions    &void
}

@[foreign: libvulkan; size: 32]
struct VkPipelineInputAssemblyStateCreateInfo {
	sType    u32
	pNext    &void
	flags    u32
	topology u32
}

@[foreign: libvulkan; size: 24]
struct VkViewport {
	x        f32
	y        f32
	width    f32
	height   f32
	minDepth f32
	maxDepth f32
}

@[foreign: libvulkan; size: 8]
struct VkOffset2D {
	x int
	y int
}

@[foreign: libvulkan; size: 8]
struct VkExtent2D {
	width  u32
	height u32
}

@[foreign: libvulkan; size: 16]
struct VkRect2D {
	offset VkOffset2D
	extent VkExtent2D
}

@[foreign: libvulkan; size: 48]
struct VkPipelineViewportStateCreateInfo {
	sType         u32
	pNext         &void
	flags         u32
	viewportCount u32
	pViewports    &void
	scissorCount  u32
	pScissors     &void
}

@[foreign: libvulkan; size: 64]
struct VkPipelineRasterizationStateCreateInfo {
	sType                   u32
	pNext                   &void
	flags                   u32
	depthClampEnable        u32
	rasterizerDiscardEnable u32
	polygonMode             u32
	cullMode                u32
	frontFace               u32
	depthBiasEnable         u32
	depthBiasConstantFactor f32
	depthBiasClamp          f32
	depthBiasSlopeFactor    f32
	lineWidth               f32
}

@[foreign: libvulkan; size: 28]
struct VkStencilOpState {
	failOp      u32
	passOp      u32
	depthFailOp u32
	compareOp   u32
	compareMask u32
	writeMask   u32
	reference   u32
}

@[foreign: libvulkan; size: 104]
struct VkPipelineDepthStencilStateCreateInfo {
	sType                 u32
	pNext                 &void
	flags                 u32
	depthTestEnable       u32
	depthWriteEnable      u32
	depthCompareOp        u32
	depthBoundsTestEnable u32
	stencilTestEnable     u32
	front                 VkStencilOpState
	back                  VkStencilOpState
	minDepthBounds        f32
	maxDepthBounds        f32
}

@[foreign: libvulkan; size: 8]
struct VkClearDepthStencilValue {
	depth   f32
	stencil u32
}

@[foreign: libvulkan; size: 48]
struct VkPipelineMultisampleStateCreateInfo {
	sType                u32
	pNext                &void
	flags                u32
	rasterizationSamples u32
}

@[foreign: libvulkan; size: 32]
struct VkPipelineColorBlendAttachmentState {
	blendEnable         u32
	srcColorBlendFactor u32
	dstColorBlendFactor u32
	colorBlendOp        u32
	srcAlphaBlendFactor u32
	dstAlphaBlendFactor u32
	alphaBlendOp        u32
	colorWriteMask      u32
}

@[foreign: libvulkan; size: 56]
struct VkPipelineColorBlendStateCreateInfo {
	sType           u32
	pNext           &void
	flags           u32
	logicOpEnable   u32
	logicOp         u32
	attachmentCount u32
	pAttachments    &void
}

@[foreign: libvulkan; size: 32]
struct VkPipelineDynamicStateCreateInfo {
	sType             u32
	pNext             &void
	flags             u32
	dynamicStateCount u32
	pDynamicStates    &void
}

@[foreign: libvulkan; size: 12]
struct VkPushConstantRange {
	stageFlags u32
	offset     u32
	size       u32
}

@[foreign: libvulkan; size: 48]
struct VkPipelineLayoutCreateInfo {
	sType                  u32
	pNext                  &void
	flags                  u32
	setLayoutCount         u32
	pSetLayouts            &void
	pushConstantRangeCount u32
	pPushConstantRanges    &void
}

@[foreign: libvulkan; size: 144]
struct VkGraphicsPipelineCreateInfo {
	sType               u32
	pNext               &void
	flags               u32
	stageCount          u32
	pStages             &void
	pVertexInputState   &void
	pInputAssemblyState &void
	pTessellationState  &void
	pViewportState      &void
	pRasterizationState &void
	pMultisampleState   &void
	pDepthStencilState  &void
	pColorBlendState    &void
	pDynamicState       &void
	layout              &void
	renderPass          &void
	subpass             u32
	basePipelineHandle  &void
	basePipelineIndex   int
}

@[foreign: libvulkan; size: 40]
struct VkShaderModuleCreateInfo {
	sType    u32
	pNext    &void
	flags    u32
	codeSize usize
	pCode    &u32
}

@[foreign: libvulkan; size: 36]
struct VkAttachmentDescription {
	flags          u32
	format         u32
	samples        u32
	loadOp         u32
	storeOp        u32
	stencilLoadOp  u32
	stencilStoreOp u32
	initialLayout  u32
	finalLayout    u32
}

@[foreign: libvulkan; size: 8]
struct VkAttachmentReference {
	attachment u32
	layout     u32
}

@[foreign: libvulkan; size: 72]
struct VkSubpassDescription {
	flags                   u32
	pipelineBindPoint       u32
	inputAttachmentCount    u32
	pInputAttachments       &void
	colorAttachmentCount    u32
	pColorAttachments       &void
	pResolveAttachments     &void
	pDepthStencilAttachment &void
	preserveAttachmentCount u32
	pPreserveAttachments    &void
}

@[foreign: libvulkan; size: 64]
struct VkRenderPassCreateInfo {
	sType           u32
	pNext           &void
	flags           u32
	attachmentCount u32
	pAttachments    &void
	subpassCount    u32
	pSubpasses      &void
	dependencyCount u32
	pDependencies   &void
}

@[foreign: libvulkan; size: 16]
struct VkComponentMapping {
	r u32
	g u32
	b u32
	a u32
}

@[foreign: libvulkan; size: 80]
struct VkImageViewCreateInfo {
	sType            u32
	pNext            &void
	flags            u32
	image            &void
	viewType         u32
	format           u32
	components       VkComponentMapping
	subresourceRange VkImageSubresourceRange
}

@[foreign: libvulkan; size: 64]
struct VkFramebufferCreateInfo {
	sType           u32
	pNext           &void
	flags           u32
	renderPass      &void
	attachmentCount u32
	pAttachments    &void
	width           u32
	height          u32
	layers          u32
}

@[foreign: libvulkan; size: 64]
struct VkRenderPassBeginInfo {
	sType       u32
	pNext       &void
	renderPass  &void
	framebuffer &void
	renderArea  VkRect2D
}

// --- Compute path structs ---

@[foreign: libvulkan; size: 24]
struct VkDescriptorSetLayoutBinding {
	binding            u32
	descriptorType     u32
	descriptorCount    u32
	stageFlags         u32
	pImmutableSamplers &void
}

@[foreign: libvulkan; size: 32]
struct VkDescriptorSetLayoutCreateInfo {
	sType        u32
	pNext        &void
	flags        u32
	bindingCount u32
	pBindings    &void
}

@[foreign: libvulkan; size: 96]
struct VkComputePipelineCreateInfo {
	sType              u32
	pNext              &void
	flags              u32
	stage              VkPipelineShaderStageCreateInfo
	layout             &void
	basePipelineHandle &void
	basePipelineIndex  int
}

@[foreign: libvulkan; size: 8]
struct VkDescriptorPoolSize {
	type            u32
	descriptorCount u32
}

@[foreign: libvulkan; size: 40]
struct VkDescriptorPoolCreateInfo {
	sType         u32
	pNext         &void
	flags         u32
	maxSets       u32
	poolSizeCount u32
	pPoolSizes    &void
}

@[foreign: libvulkan; size: 40]
struct VkDescriptorSetAllocateInfo {
	sType              u32
	pNext              &void
	descriptorPool     &void
	descriptorSetCount u32
	pSetLayouts        &void
}

@[foreign: libvulkan; size: 80]
struct VkSamplerCreateInfo {
	sType            u32
	pNext            &void
	flags            u32
	magFilter        u32
	minFilter        u32
	mipmapMode       u32
	addressModeU     u32
	addressModeV     u32
	addressModeW     u32
	mipLodBias       f32
	anisotropyEnable u32
	maxAnisotropy    f32
	compareEnable    u32
	compareOp        u32
	minLod           f32
	maxLod           f32
	borderColor      u32
}

@[foreign: libvulkan; size: 24]
struct VkDescriptorImageInfo {
	sampler     &void
	imageView   &void
	imageLayout u32
}

@[foreign: libvulkan; size: 64]
struct VkWriteDescriptorSet {
	sType           u32
	pNext           &void
	dstSet          &void
	dstBinding      u32
	dstArrayElement u32
	descriptorCount u32
	descriptorType  u32
	pImageInfo      &void
}

c_vk_success :: 0
c_vk_structure_type_application_info :: u32(0)
c_vk_structure_type_instance_create_info :: u32(1)
c_vk_structure_type_device_queue_create_info :: u32(2)
c_vk_structure_type_device_create_info :: u32(3)
c_vk_structure_type_image_create_info :: u32(14)
c_vk_structure_type_memory_allocate_info :: u32(5)
c_vk_structure_type_command_pool_create_info :: u32(39)
c_vk_structure_type_command_buffer_allocate_info :: u32(40)
c_vk_structure_type_command_buffer_begin_info :: u32(42)
c_vk_structure_type_submit_info :: u32(4)
c_vk_structure_type_image_memory_barrier :: u32(45)
c_vk_structure_type_buffer_create_info :: u32(12)

c_vk_image_type_2d :: u32(1)
c_vk_format_r8g8b8a8_unorm :: u32(37)
c_vk_sample_count_1 :: u32(1)
c_vk_image_tiling_optimal :: u32(0)
c_vk_image_layout_undefined :: u32(0)
c_vk_image_layout_general :: u32(1)
c_vk_image_usage_transfer_dst :: u32(2)
c_vk_image_usage_transfer_src :: u32(1)
c_vk_image_usage_color_attachment :: u32(16)
c_vk_image_usage_sampled :: u32(4)
c_vk_image_aspect_color :: u32(1)
c_vk_image_aspect_depth :: u32(2)
c_vk_format_d32_sfloat :: u32(126)
c_vk_image_usage_depth_stencil_attachment :: u32(32)
c_vk_queue_graphics_bit :: u32(1)
c_vk_max_physical_devices :: 16
c_vk_rank_discrete_gpu :: 4
c_vk_immediate_batch_max_vertices :: 16384
c_vk_memory_property_host_visible :: u32(2)
c_vk_memory_property_host_coherent :: u32(4)
c_vk_memory_property_device_local :: u32(1)
c_vk_access_transfer_write :: u32(4096)
c_vk_access_transfer_read :: u32(2048)
c_vk_pipeline_stage_top_of_pipe :: u32(1)
c_vk_pipeline_stage_transfer :: u32(4096)
c_vk_command_pool_create_reset_command_buffer :: u32(2)
c_vk_command_buffer_level_primary :: u32(0)
c_vk_command_buffer_usage_one_time_submit :: u32(1)
c_vk_buffer_usage_transfer_src :: u32(1)
c_vk_buffer_usage_transfer_dst :: u32(2)
c_vk_buffer_usage_vertex_buffer :: u32(128)
c_vk_buffer_usage_index_buffer :: u32(64)
c_vk_queue_family_ignored :: u32(0xffffffff)

// draw path constants
c_vk_api_version_1_1 :: u32(4198400) // 1.1 allows the flipped viewport with negative height
c_vk_structure_type_shader_module_create_info :: u32(16)
c_vk_structure_type_pipeline_shader_stage_create_info :: u32(18)
c_vk_structure_type_pipeline_vertex_input_state_create_info :: u32(19)
c_vk_structure_type_pipeline_input_assembly_state_create_info :: u32(20)
c_vk_structure_type_pipeline_viewport_state_create_info :: u32(22)
c_vk_structure_type_pipeline_rasterization_state_create_info :: u32(23)
c_vk_structure_type_pipeline_multisample_state_create_info :: u32(24)
c_vk_structure_type_pipeline_depth_stencil_state_create_info :: u32(25)
c_vk_structure_type_pipeline_color_blend_state_create_info :: u32(26)
c_vk_structure_type_pipeline_dynamic_state_create_info :: u32(27)
c_vk_structure_type_graphics_pipeline_create_info :: u32(28)
c_vk_structure_type_pipeline_layout_create_info :: u32(30)
c_vk_structure_type_render_pass_create_info :: u32(38)
c_vk_structure_type_image_view_create_info :: u32(15)
c_vk_structure_type_framebuffer_create_info :: u32(37)
c_vk_structure_type_render_pass_begin_info :: u32(43)
c_vk_shader_stage_vertex :: u32(1)
c_vk_shader_stage_fragment :: u32(16)
c_vk_vertex_input_rate_vertex :: u32(0)
c_vk_primitive_topology_triangle_list :: u32(3)
c_vk_primitive_topology_line_list :: u32(1)
c_vk_primitive_topology_point_list :: u32(0)
c_vk_polygon_mode_fill :: u32(0)
c_vk_cull_mode_none :: u32(0)
c_vk_front_face_counter_clockwise :: u32(0)
c_vk_blend_factor_one :: u32(1)
c_vk_blend_factor_src_alpha :: u32(6)
c_vk_blend_factor_one_minus_src_alpha :: u32(7)
c_vk_blend_op_add :: u32(0)
c_vk_color_component_all :: u32(15) // R|G|B|A
c_vk_dynamic_state_viewport :: u32(0)
c_vk_dynamic_state_scissor :: u32(1)
c_vk_pipeline_bind_point_graphics :: u32(0)
c_vk_subpass_contents_inline :: u32(0)
c_vk_image_view_type_2d :: u32(1)
c_vk_attachment_load_op_load :: u32(0)
c_vk_attachment_store_op_store :: u32(0)
c_vk_attachment_load_op_dont_care :: u32(2)
c_vk_attachment_store_op_dont_care :: u32(1)
c_vk_index_type_uint16 :: u32(0)
c_vk_format_r32g32_sfloat :: u32(103)
c_vk_format_r32g32b32_sfloat :: u32(106)
c_vk_format_r32g32b32a32_sfloat :: u32(109)
c_vk_push_constant_stages :: u32(17) // VERTEX|FRAGMENT
c_vk_push_constant_size :: 96 // mvp mat4, tint vec4 and opts vec4

fn vk_create_shader_module(device &void, info &VkShaderModuleCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateShaderModule'
fn vk_destroy_shader_module(device &void, module &void, allocator &void) $foreign libvulkan 'vkDestroyShaderModule'
fn vk_create_pipeline_layout(device &void, info &VkPipelineLayoutCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreatePipelineLayout'
fn vk_destroy_pipeline_layout(device &void, layout &void, allocator &void) $foreign libvulkan 'vkDestroyPipelineLayout'
fn vk_create_render_pass(device &void, info &VkRenderPassCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateRenderPass'
fn vk_destroy_render_pass(device &void, render_pass &void, allocator &void) $foreign libvulkan 'vkDestroyRenderPass'
fn vk_create_graphics_pipelines(device &void, cache &void, count u32, infos &VkGraphicsPipelineCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateGraphicsPipelines'
fn vk_destroy_pipeline(device &void, pipeline &void, allocator &void) $foreign libvulkan 'vkDestroyPipeline'
fn vk_create_image_view(device &void, info &VkImageViewCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateImageView'
fn vk_destroy_image_view(device &void, view &void, allocator &void) $foreign libvulkan 'vkDestroyImageView'
fn vk_create_framebuffer(device &void, info &VkFramebufferCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateFramebuffer'
fn vk_destroy_framebuffer(device &void, framebuffer &void, allocator &void) $foreign libvulkan 'vkDestroyFramebuffer'
fn vk_cmd_begin_render_pass(command_buffer &void, info &VkRenderPassBeginInfo, contents u32) $foreign libvulkan 'vkCmdBeginRenderPass'
fn vk_cmd_end_render_pass(command_buffer &void) $foreign libvulkan 'vkCmdEndRenderPass'
fn vk_cmd_bind_pipeline(command_buffer &void, bind_point u32, pipeline &void) $foreign libvulkan 'vkCmdBindPipeline'
fn vk_cmd_bind_vertex_buffers(command_buffer &void, first u32, count u32, buffers &&void, offsets &u64) $foreign libvulkan 'vkCmdBindVertexBuffers'
fn vk_cmd_bind_index_buffer(command_buffer &void, buffer &void, offset u64, index_type u32) $foreign libvulkan 'vkCmdBindIndexBuffer'
fn vk_cmd_push_constants(command_buffer &void, layout &void, stages u32, offset u32, size u32, values &void) $foreign libvulkan 'vkCmdPushConstants'
fn vk_cmd_set_viewport(command_buffer &void, first u32, count u32, viewports &VkViewport) $foreign libvulkan 'vkCmdSetViewport'
fn vk_cmd_set_scissor(command_buffer &void, first u32, count u32, scissors &VkRect2D) $foreign libvulkan 'vkCmdSetScissor'
fn vk_cmd_draw(command_buffer &void, vertex_count u32, instance_count u32, first_vertex u32, first_instance u32) $foreign libvulkan 'vkCmdDraw'
fn vk_cmd_draw_indexed(command_buffer &void, index_count u32, instance_count u32, first_index u32, vertex_offset int, first_instance u32) $foreign libvulkan 'vkCmdDrawIndexed'

// compute path constants
c_vk_structure_type_descriptor_set_layout_create_info :: u32(32)
c_vk_structure_type_compute_pipeline_create_info :: u32(29)
c_vk_structure_type_descriptor_pool_create_info :: u32(33)
c_vk_structure_type_descriptor_set_allocate_info :: u32(34)
c_vk_structure_type_write_descriptor_set :: u32(35)
c_vk_descriptor_type_storage_image :: u32(3)
c_vk_descriptor_type_combined_image_sampler :: u32(1)
c_vk_structure_type_sampler_create_info :: u32(31)
c_vk_filter_nearest :: u32(0)
c_vk_filter_linear :: u32(1)
c_vk_sampler_mipmap_mode_nearest :: u32(0)
c_vk_sampler_address_mode_repeat :: u32(0)
c_vk_sampler_address_mode_mirrored_repeat :: u32(1)
c_vk_sampler_address_mode_clamp_to_edge :: u32(2)
c_vk_border_color_float_transparent_black :: u32(0)
c_vk_shader_stage_compute :: u32(32)
c_vk_pipeline_bind_point_compute :: u32(1)
c_vk_image_usage_storage :: u32(8)

fn vk_create_sampler(device &void, info &VkSamplerCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateSampler'
fn vk_destroy_sampler(device &void, sampler &void, allocator &void) $foreign libvulkan 'vkDestroySampler'
fn vk_create_descriptor_set_layout(device &void, info &VkDescriptorSetLayoutCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateDescriptorSetLayout'
fn vk_destroy_descriptor_set_layout(device &void, set_layout &void, allocator &void) $foreign libvulkan 'vkDestroyDescriptorSetLayout'
fn vk_create_compute_pipelines(device &void, cache &void, count u32, infos &VkComputePipelineCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateComputePipelines'
fn vk_create_descriptor_pool(device &void, info &VkDescriptorPoolCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateDescriptorPool'
fn vk_destroy_descriptor_pool(device &void, pool &void, allocator &void) $foreign libvulkan 'vkDestroyDescriptorPool'
fn vk_allocate_descriptor_sets(device &void, info &VkDescriptorSetAllocateInfo, out &&void) int $foreign libvulkan 'vkAllocateDescriptorSets'
fn vk_update_descriptor_sets(device &void, write_count u32, writes &VkWriteDescriptorSet, copy_count u32, copies &void) $foreign libvulkan 'vkUpdateDescriptorSets'
fn vk_cmd_bind_descriptor_sets(command_buffer &void, bind_point u32, layout &void, first u32, count u32, sets &&void, dynamic_offset_count u32, dynamic_offsets &void) $foreign libvulkan 'vkCmdBindDescriptorSets'
fn vk_cmd_dispatch(command_buffer &void, x u32, y u32, z u32) $foreign libvulkan 'vkCmdDispatch'

fn vk_create_instance(info &VkInstanceCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateInstance'
fn vk_destroy_instance(instance &void, allocator &void) $foreign libvulkan 'vkDestroyInstance'
fn vk_enumerate_physical_devices(instance &void, count &u32, physical_devices &&void) int $foreign libvulkan 'vkEnumeratePhysicalDevices'
fn vk_get_physical_device_queue_family_properties(device &void, count &u32, properties &VkQueueFamilyProperties) $foreign libvulkan 'vkGetPhysicalDeviceQueueFamilyProperties'
fn vk_get_physical_device_memory_properties(device &void, properties &void) $foreign libvulkan 'vkGetPhysicalDeviceMemoryProperties'
fn vk_get_physical_device_properties(device &void, properties &void) $foreign libvulkan 'vkGetPhysicalDeviceProperties'
fn vk_create_device(physical_device &void, info &VkDeviceCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateDevice'
fn vk_destroy_device(device &void, allocator &void) $foreign libvulkan 'vkDestroyDevice'
fn vk_get_device_queue(device &void, family u32, index u32, out &&void) $foreign libvulkan 'vkGetDeviceQueue'
fn vk_create_image(device &void, info &VkImageCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateImage'
fn vk_destroy_image(device &void, image &void, allocator &void) $foreign libvulkan 'vkDestroyImage'
fn vk_get_image_memory_requirements(device &void, image &void, out &VkMemoryRequirements) $foreign libvulkan 'vkGetImageMemoryRequirements'
fn vk_allocate_memory(device &void, info &VkMemoryAllocateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkAllocateMemory'
fn vk_free_memory(device &void, memory &void, allocator &void) $foreign libvulkan 'vkFreeMemory'
fn vk_bind_image_memory(device &void, image &void, memory &void, offset u64) int $foreign libvulkan 'vkBindImageMemory'
fn vk_map_memory(device &void, memory &void, offset u64, size u64, flags u32, out &&void) int $foreign libvulkan 'vkMapMemory'
fn vk_unmap_memory(device &void, memory &void) $foreign libvulkan 'vkUnmapMemory'
fn vk_get_image_subresource_layout(device &void, image &void, subresource &VkImageSubresource, out &VkSubresourceLayout) $foreign libvulkan 'vkGetImageSubresourceLayout'
fn vk_create_command_pool(device &void, info &VkCommandPoolCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateCommandPool'
fn vk_destroy_command_pool(device &void, pool &void, allocator &void) $foreign libvulkan 'vkDestroyCommandPool'
fn vk_allocate_command_buffers(device &void, info &VkCommandBufferAllocateInfo, out &&void) int $foreign libvulkan 'vkAllocateCommandBuffers'
fn vk_begin_command_buffer(command_buffer &void, info &VkCommandBufferBeginInfo) int $foreign libvulkan 'vkBeginCommandBuffer'
fn vk_end_command_buffer(command_buffer &void) int $foreign libvulkan 'vkEndCommandBuffer'
fn vk_reset_command_buffer(command_buffer &void, flags u32) int $foreign libvulkan 'vkResetCommandBuffer'
fn vk_cmd_pipeline_barrier(command_buffer &void, src_stages u32, dst_stages u32, dependency_flags u32, memory_barrier_count u32, memory_barriers &void, buffer_barrier_count u32, buffer_barriers &void, image_barrier_count u32, image_barriers &VkImageMemoryBarrier) $foreign libvulkan 'vkCmdPipelineBarrier'
fn vk_cmd_clear_color_image(command_buffer &void, image &void, layout u32, color &void, range_count u32, ranges &VkImageSubresourceRange) $foreign libvulkan 'vkCmdClearColorImage'
fn vk_cmd_clear_depth_stencil_image(command_buffer &void, image &void, layout u32, depth &void, range_count u32, ranges &VkImageSubresourceRange) $foreign libvulkan 'vkCmdClearDepthStencilImage'
fn vk_cmd_copy_image_to_buffer(command_buffer &void, image &void, layout u32, buffer &void, region_count u32, regions &VkBufferImageCopy) $foreign libvulkan 'vkCmdCopyImageToBuffer'
fn vk_cmd_copy_buffer_to_image(command_buffer &void, buffer &void, image &void, layout u32, region_count u32, regions &VkBufferImageCopy) $foreign libvulkan 'vkCmdCopyBufferToImage'
fn vk_queue_submit(queue &void, count u32, submits &VkSubmitInfo, fence &void) int $foreign libvulkan 'vkQueueSubmit'
fn vk_queue_wait_idle(queue &void) int $foreign libvulkan 'vkQueueWaitIdle'
fn vk_enumerate_instance_extension_properties(layer &char, count &u32, properties &VkExtensionProperties) int $foreign libvulkan 'vkEnumerateInstanceExtensionProperties'
fn vk_enumerate_device_extension_properties(physical_device &void, layer &char, count &u32, properties &VkExtensionProperties) int $foreign libvulkan 'vkEnumerateDeviceExtensionProperties'
fn vk_create_buffer(device &void, info &VkBufferCreateInfo, allocator &void, out &&void) int $foreign libvulkan 'vkCreateBuffer'
fn vk_destroy_buffer(device &void, buffer &void, allocator &void) $foreign libvulkan 'vkDestroyBuffer'
fn vk_get_buffer_memory_requirements(device &void, buffer &void, out &VkMemoryRequirements) $foreign libvulkan 'vkGetBufferMemoryRequirements'
fn vk_bind_buffer_memory(device &void, buffer &void, memory &void, offset u64) int $foreign libvulkan 'vkBindBufferMemory'

struct VkHostBuffer {
	buffer &void
	memory &void
}

struct VkState {
	instance                         &void
	physical_device                  &void
	device                           &void
	queue                            &void
	queue_family                     u32
	command_pool                     &void
	command_buffer                   &void
	memory_properties                VkPhysicalDeviceMemoryProperties
	render_pass                      &void
	msaa_render_pass                 &void
	msaa_render_pass_samples         int
	immediate_pipeline_samples       int
	immediate_vertices               []f32
	immediate_vertex_count           int
	immediate_topology               u32
	immediate_batch_scissor          Rect
	immediate_batch_viewport         Rect
	pipeline_layout                  &void
	texture_set_layout               &void
	builtin_vertex_module            &void
	builtin_fragment_module          &void
	builtin_textured_fragment_module &void
	immediate_pipeline_points        &void
	immediate_pipeline_lines         &void
	immediate_pipeline_triangles     &void
	has_win32_surface                bool // `VK_KHR_surface` and `VK_KHR_win32_surface` are enabled
	has_swapchain                    bool // `VK_KHR_swapchain` is enabled
}

fn backend_kind() Backend {
	return .vulkan
}

fn (c &Context) vk_state_of() &VkState {
	return &VkState(c.backend_state)
}

$load './shader_spirv.w'
$load './backend_vk_spirv.w'
$load './backend_vk_setup.w'
$load './backend_vk_draw.w'
$if @os.windows {
	$load './backend_vk_win32.w'
}
$load './geometry_2d.w'
