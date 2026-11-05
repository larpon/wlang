// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// vk_setup_pipeline builds the built-in shader modules, the single-sample render pass and the pipeline layout that
// all draws share.
fn (c &Context) vk_setup_pipeline(vk_state &VkState) ! {
	vertex_words := vk_spirv_vertex()
	vk_state.builtin_vertex_module = vk_state.make_shader_module(vertex_words)
	vertex_words.free()
	if vk_state.builtin_vertex_module == nil {
		return error('gfx: vkCreateShaderModule (vertex) failed'@error)
	}
	fragment_words := vk_spirv_fragment()
	vk_state.builtin_fragment_module = vk_state.make_shader_module(fragment_words)
	fragment_words.free()
	if vk_state.builtin_fragment_module == nil {
		return error('gfx: vkCreateShaderModule (fragment) failed'@error)
	}
	textured_fragment_words := vk_spirv_textured_fragment()
	vk_state.builtin_textured_fragment_module = vk_state.make_shader_module(textured_fragment_words)
	textured_fragment_words.free()
	if vk_state.builtin_textured_fragment_module == nil {
		return error('gfx: vkCreateShaderModule (textured fragment) failed'@error)
	}
	// color and depth attachments stay in GENERAL, loadOp LOAD keeps the clear of `backend_begin_pass`
	attachments := [
		VkAttachmentDescription{format: c_vk_format_r8g8b8a8_unorm, samples: c_vk_sample_count_1, loadOp: c_vk_attachment_load_op_load, storeOp: c_vk_attachment_store_op_store, stencilLoadOp: c_vk_attachment_load_op_dont_care, stencilStoreOp: c_vk_attachment_store_op_dont_care, initialLayout: c_vk_image_layout_general, finalLayout: c_vk_image_layout_general},
		VkAttachmentDescription{format: c_vk_format_d32_sfloat, samples: c_vk_sample_count_1, loadOp: c_vk_attachment_load_op_load, storeOp: c_vk_attachment_store_op_store, stencilLoadOp: c_vk_attachment_load_op_dont_care, stencilStoreOp: c_vk_attachment_store_op_dont_care, initialLayout: c_vk_image_layout_general, finalLayout: c_vk_image_layout_general},
	]
	color_reference := VkAttachmentReference{
		attachment: u32(0)
		layout:     c_vk_image_layout_general
	}
	depth_reference := VkAttachmentReference{
		attachment: u32(1)
		layout:     c_vk_image_layout_general
	}
	subpass := VkSubpassDescription{
		pipelineBindPoint:       c_vk_pipeline_bind_point_graphics
		colorAttachmentCount:    u32(1)
		pColorAttachments:       &void(&color_reference)
		pDepthStencilAttachment: &void(&depth_reference)
	}
	render_pass_info := VkRenderPassCreateInfo{
		sType:           c_vk_structure_type_render_pass_create_info
		attachmentCount: u32(2)
		pAttachments:    &void(&attachments[0])
		subpassCount:    u32(1)
		pSubpasses:      &void(&subpass)
	}
	render_pass := &void(0)
	result :: vk_create_render_pass(vk_state.device, &render_pass_info, nil, &render_pass)
	attachments.free()
	if result != c_vk_success {
		return error('gfx: vkCreateRenderPass failed'@error)
	}
	vk_state.render_pass = render_pass
	// binding 0 is the texture of the textured fragment shader, untextured draws leave the set empty
	texture_binding := VkDescriptorSetLayoutBinding{
		binding:         u32(0)
		descriptorType:  c_vk_descriptor_type_combined_image_sampler
		descriptorCount: u32(1)
		stageFlags:      c_vk_shader_stage_fragment
	}
	set_layout_info := VkDescriptorSetLayoutCreateInfo{
		sType:        c_vk_structure_type_descriptor_set_layout_create_info
		bindingCount: u32(1)
		pBindings:    &void(&texture_binding)
	}
	set_layout := &void(0)
	if vk_create_descriptor_set_layout(vk_state.device, &set_layout_info, nil, &set_layout) != c_vk_success {
		return error('gfx: vkCreateDescriptorSetLayout (texture) failed'@error)
	}
	vk_state.texture_set_layout = set_layout
	push_range := VkPushConstantRange{
		stageFlags: c_vk_push_constant_stages
		offset:     u32(0)
		size:       u32(c_vk_push_constant_size)
	}
	layout_info := VkPipelineLayoutCreateInfo{
		sType:                  c_vk_structure_type_pipeline_layout_create_info
		setLayoutCount:         u32(1)
		pSetLayouts:            &void(&set_layout)
		pushConstantRangeCount: u32(1)
		pPushConstantRanges:    &void(&push_range)
	}
	pipeline_layout := &void(0)
	if vk_create_pipeline_layout(vk_state.device, &layout_info, nil, &pipeline_layout) != c_vk_success {
		return error('gfx: vkCreatePipelineLayout failed'@error)
	}
	vk_state.pipeline_layout = pipeline_layout
}

fn (c &Context) vk_shutdown_pipeline(vk_state &VkState) {
	vk_state.discard_immediate_pipelines()
	if vk_state.pipeline_layout != nil {
		vk_destroy_pipeline_layout(vk_state.device, vk_state.pipeline_layout, nil)
		vk_state.pipeline_layout = nil
	}
	if vk_state.texture_set_layout != nil {
		vk_destroy_descriptor_set_layout(vk_state.device, vk_state.texture_set_layout, nil)
		vk_state.texture_set_layout = nil
	}
	if vk_state.render_pass != nil {
		vk_destroy_render_pass(vk_state.device, vk_state.render_pass, nil)
		vk_state.render_pass = nil
	}
	if vk_state.builtin_vertex_module != nil {
		vk_destroy_shader_module(vk_state.device, vk_state.builtin_vertex_module, nil)
		vk_state.builtin_vertex_module = nil
	}
	if vk_state.builtin_fragment_module != nil {
		vk_destroy_shader_module(vk_state.device, vk_state.builtin_fragment_module, nil)
		vk_state.builtin_fragment_module = nil
	}
	if vk_state.builtin_textured_fragment_module != nil {
		vk_destroy_shader_module(vk_state.device, vk_state.builtin_textured_fragment_module, nil)
		vk_state.builtin_textured_fragment_module = nil
	}
}

fn (c &Context) vk_make_image_view(vk_state &VkState, slot &ImageSlot) ! {
	view_info := VkImageViewCreateInfo{
		sType:            c_vk_structure_type_image_view_create_info
		image:            slot.vk_image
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
		return error('gfx: vkCreateImageView failed'@error)
	}
	slot.vk_view = view
}

fn (c &Context) vk_discard_image_view(vk_state &VkState, slot &ImageSlot) {
	if slot.vk_view != nil {
		vk_destroy_image_view(vk_state.device, slot.vk_view, nil)
		slot.vk_view = nil
	}
}

// backend_end_pass finishes the current pass and draws the batched 2D primitives.
fn (c &Context) backend_end_pass() {
	c.vk_flush_immediate()
}

fn (s &VkState) make_shader_module(words []u32) &void {
	if words.len == 0 {
		return nil
	}
	module_info := VkShaderModuleCreateInfo{
		sType:    c_vk_structure_type_shader_module_create_info
		codeSize: usize(words.len * 4)
		pCode:    &words[0]
	}
	module := &void(0)
	if vk_create_shader_module(s.device, &module_info, nil, &module) != c_vk_success {
		return nil
	}
	return module
}

// backend_make_shader compiles the WSL source of `slot`, a fragment shader also gets a SPIR-V module that replaces
// the built-in fragment stage.
fn (c &Context) backend_make_shader(slot &ShaderSlot) ! {
	if slot.desc.source == '' {
		return
	}
	program :: compile_shader(slot.desc.source, c.allocator)
	if !program.valid {
		return error('gfx: shader compile failed: ${program.err}'@error)
	}
	slot.program = program
	if program.kind == .fragment {
		vk_state := c.vk_state_of()
		words := shader_to_spirv_fragment(&program, c.allocator)
		slot.vk_fragment_module = vk_state.make_shader_module(words)
		words.free()
	}
}

fn (c &Context) backend_discard_shader(slot &ShaderSlot) {
	if slot.vk_fragment_module != nil {
		vk_state :: c.vk_state_of()
		vk_destroy_shader_module(vk_state.device, slot.vk_fragment_module, nil)
		slot.vk_fragment_module = nil
	}
	if slot.program.valid {
		program_free(&slot.program)
		slot.program.valid = false
	}
}

// backend_discard_pipeline destroys the lazily built VkPipeline of `slot`.
fn (c &Context) backend_discard_pipeline(slot &PipelineSlot) {
	if slot.vk_pipeline == nil && slot.vk_textured_pipeline == nil {
		return
	}
	vk_state :: c.vk_state_of()
	if slot.vk_pipeline != nil {
		vk_destroy_pipeline(vk_state.device, slot.vk_pipeline, nil)
		slot.vk_pipeline = nil
	}
	if slot.vk_textured_pipeline != nil {
		vk_destroy_pipeline(vk_state.device, slot.vk_textured_pipeline, nil)
		slot.vk_textured_pipeline = nil
	}
}

fn vk_vertex_format(format VertexFormat) u32 {
	if format == .float2 {
		return c_vk_format_r32g32_sfloat
	}
	if format == .float3 {
		return c_vk_format_r32g32b32_sfloat
	}
	if format == .float4 {
		return c_vk_format_r32g32b32a32_sfloat
	}
	return c_vk_format_r8g8b8a8_unorm // ubyte4n
}

// vk_trace prints `msg` to stderr with `-d gfx_trace_vk`, and nothing without it.
fn vk_trace(msg string) {
	$if @d.gfx_trace_vk {
		eprintln(msg)
	}
}

fn vk_compare_op(compare_func CompareFunc) u32 {
	return match compare_func {
		.never { u32(0) }
		.less { u32(1) }
		.equal { u32(2) }
		.less_equal { u32(3) }
		.greater { u32(4) }
		.not_equal { u32(5) }
		.greater_equal { u32(6) }
		.always { u32(7) }
	}
}

fn vk_topology(primitive PrimitiveType) u32 {
	if primitive == .lines {
		return c_vk_primitive_topology_line_list
	}
	if primitive == .points {
		return c_vk_primitive_topology_point_list
	}
	return c_vk_primitive_topology_triangle_list
}

// vk_build_pipeline builds and caches the VkPipeline for vertex layout and topology of `pipeline_slot`. `is_textured`
// selects the variant sampling the current image, a layout with a uv attribute draws with either variant.
fn (c &Context) vk_build_pipeline(vk_state &VkState, pipeline_slot &PipelineSlot, is_textured bool, target &ImageSlot) ! {
	fragment_module :: c.vk_shader_module_of(pipeline_slot.shader)
	pipeline :: vk_state.create_pipeline(pipeline_slot.position_format, pipeline_slot.position_offset, pipeline_slot.color_format, pipeline_slot.color_offset, pipeline_slot.uv_offset, pipeline_slot.stride, vk_topology(pipeline_slot.primitive), fragment_module, is_textured, pipeline_slot.depth_write, pipeline_slot.depth_compare, target.desc.sample_count, vk_state.render_pass_for(target))!
	if is_textured {
		pipeline_slot.vk_textured_pipeline = pipeline
	} else {
		pipeline_slot.vk_pipeline = pipeline
	}
}

// vk_shader_module_of returns the shader's translated SPIR-V fragment module, or
// `nil` for a stale handle or the built-in shader with empty source.
fn (c &Context) vk_shader_module_of(shader Shader) &void {
	slot :: c.shader_slot(shader) or { return nil }
	return slot.vk_fragment_module
}

// create_pipeline returns a new VkPipeline for a vertex layout and topology. A non `nil` `custom_fragment_module`
// replaces the built-in fragment stage.
fn (s &VkState) create_pipeline(position_format VertexFormat, position_offset int, color_format VertexFormat, color_offset int, uv_offset int, stride int, topology u32, custom_fragment_module &void, is_textured bool, is_depth_write bool, depth_compare CompareFunc, samples int, render_pass &void) !&void {
	main_name :: &char('main'.str)
	fragment_module :: if custom_fragment_module != nil {
		custom_fragment_module
	} else if is_textured {
		s.builtin_textured_fragment_module
	} else {
		s.builtin_fragment_module
	}
	vertex_stage := VkPipelineShaderStageCreateInfo{
		sType:  c_vk_structure_type_pipeline_shader_stage_create_info
		stage:  c_vk_shader_stage_vertex
		module: s.builtin_vertex_module
		pName:  main_name
	}
	fragment_stage :: VkPipelineShaderStageCreateInfo{
		sType:  c_vk_structure_type_pipeline_shader_stage_create_info
		stage:  c_vk_shader_stage_fragment
		module: fragment_module
		pName:  main_name
	}
	stages := [vertex_stage, fragment_stage]
	vertex_layout := VkVertexInputBindingDescription{
		binding:   u32(0)
		stride:    u32(stride)
		inputRate: c_vk_vertex_input_rate_vertex
	}
	position_attribute := VkVertexInputAttributeDescription{
		location: u32(0)
		binding:  u32(0)
		format:   vk_vertex_format(position_format)
		offset:   u32(position_offset)
	}

	// the vertex shader reads all three locations, an absent color or uv reads the position instead and
	// `opts.x` tells the shader to ignore that color
	color_attribute := VkVertexInputAttributeDescription{
		location: u32(1)
		binding:  u32(0)
		format:   vk_vertex_format(color_format)
		offset:   u32(color_offset)
	}
	if color_offset < 0 {
		color_attribute.format = vk_vertex_format(position_format)
		color_attribute.offset = u32(position_offset)
	}
	uv_attribute := VkVertexInputAttributeDescription{
		location: u32(2)
		binding:  u32(0)
		format:   c_vk_format_r32g32_sfloat
		offset:   u32(uv_offset)
	}
	if uv_offset < 0 {
		uv_attribute.offset = u32(position_offset)
	}
	attributes := [position_attribute, color_attribute, uv_attribute]
	vertex_input := VkPipelineVertexInputStateCreateInfo{
		sType:                           c_vk_structure_type_pipeline_vertex_input_state_create_info
		vertexBindingDescriptionCount:   u32(1)
		pVertexBindingDescriptions:      &void(&vertex_layout)
		vertexAttributeDescriptionCount: u32(3)
		pVertexAttributeDescriptions:    &void(&attributes[0])
	}
	input_assembly := VkPipelineInputAssemblyStateCreateInfo{
		sType:    c_vk_structure_type_pipeline_input_assembly_state_create_info
		topology: topology
	}
	viewport_state := VkPipelineViewportStateCreateInfo{
		sType:         c_vk_structure_type_pipeline_viewport_state_create_info
		viewportCount: u32(1)
		scissorCount:  u32(1)
	}
	rasterization := VkPipelineRasterizationStateCreateInfo{
		sType:       c_vk_structure_type_pipeline_rasterization_state_create_info
		polygonMode: c_vk_polygon_mode_fill
		cullMode:    c_vk_cull_mode_none
		frontFace:   c_vk_front_face_counter_clockwise
		lineWidth:   f32(1.0)
	}
	multisample := VkPipelineMultisampleStateCreateInfo{
		sType:                c_vk_structure_type_pipeline_multisample_state_create_info
		rasterizationSamples: u32(samples)
	}
	blend_attachment := VkPipelineColorBlendAttachmentState{
		blendEnable:         u32(1)
		srcColorBlendFactor: c_vk_blend_factor_src_alpha
		dstColorBlendFactor: c_vk_blend_factor_one_minus_src_alpha
		colorBlendOp:        c_vk_blend_op_add
		srcAlphaBlendFactor: c_vk_blend_factor_one
		dstAlphaBlendFactor: c_vk_blend_factor_one_minus_src_alpha
		alphaBlendOp:        c_vk_blend_op_add
		colorWriteMask:      c_vk_color_component_all
	}
	color_blend := VkPipelineColorBlendStateCreateInfo{
		sType:           c_vk_structure_type_pipeline_color_blend_state_create_info
		attachmentCount: u32(1)
		pAttachments:    &void(&blend_attachment)
	}
	dynamic_states := [c_vk_dynamic_state_viewport, c_vk_dynamic_state_scissor]
	dynamic_state := VkPipelineDynamicStateCreateInfo{
		sType:             c_vk_structure_type_pipeline_dynamic_state_create_info
		dynamicStateCount: u32(2)
		pDynamicStates:    &void(&dynamic_states[0])
	}

	// the subpass has a depth attachment, the 2D primitives leave it untouched
	depth_stencil := VkPipelineDepthStencilStateCreateInfo{
		sType:            c_vk_structure_type_pipeline_depth_stencil_state_create_info
		depthTestEnable:  if depth_compare == .always && !is_depth_write {
			u32(0)
		} else {
			u32(1)
		}
		depthWriteEnable: if is_depth_write { u32(1) } else { u32(0) }
		depthCompareOp:   vk_compare_op(depth_compare)
		maxDepthBounds:   f32(1.0)
	}
	pipeline_info := VkGraphicsPipelineCreateInfo{
		sType:               c_vk_structure_type_graphics_pipeline_create_info
		stageCount:          u32(2)
		pStages:             &void(&stages[0])
		pVertexInputState:   &void(&vertex_input)
		pInputAssemblyState: &void(&input_assembly)
		pViewportState:      &void(&viewport_state)
		pRasterizationState: &void(&rasterization)
		pMultisampleState:   &void(&multisample)
		pDepthStencilState:  &void(&depth_stencil)
		pColorBlendState:    &void(&color_blend)
		pDynamicState:       &void(&dynamic_state)
		layout:              s.pipeline_layout
		renderPass:          render_pass
		subpass:             u32(0)
		basePipelineIndex:   -1
	}
	pipeline := &void(0)
	result :: vk_create_graphics_pipelines(s.device, nil, u32(1), &pipeline_info, nil, &pipeline)
	vk_trace('gfx: vkCreateGraphicsPipelines samples=${samples} res=${result}'@temp)
	stages.free()
	attributes.free()
	dynamic_states.free()
	if result != c_vk_success {
		return error('gfx: vkCreateGraphicsPipelines failed (code ${result})'@error)
	}
	return pipeline
}

// VkTextureDescriptor is the per draw descriptor set sampling the current image, with its pool and sampler.
struct VkTextureDescriptor {
	pool           &void
	sampler        &void
	descriptor_set &void
}

fn (c &Context) vk_current_image() &ImageSlot {
	slot :: c.image_slot(c.applied_image) or { return nil }
	return slot
}

fn vk_filter(filter Filter) u32 {
	if filter == .linear {
		return c_vk_filter_linear
	}
	return c_vk_filter_nearest
}

fn vk_address_mode(wrap Wrap) u32 {
	if wrap == .clamp_to_edge {
		return c_vk_sampler_address_mode_clamp_to_edge
	}
	if wrap == .mirrored_repeat {
		return c_vk_sampler_address_mode_mirrored_repeat
	}
	return c_vk_sampler_address_mode_repeat
}

// vk_make_texture_descriptor returns the descriptor set sampling `texture` with the current sampler, nearest/repeat
// if there is none. A `nil` `descriptor_set` means the build failed.
fn (c &Context) vk_make_texture_descriptor(vk_state &VkState, texture &ImageSlot) VkTextureDescriptor {
	descriptor := VkTextureDescriptor{}
	sampler_desc := SamplerDesc{}
	sampler_slot :: c.sampler_slot(c.applied_sampler) or { nil }
	if sampler_slot != nil {
		sampler_desc = sampler_slot.desc
	}
	sampler_info := VkSamplerCreateInfo{
		sType:        c_vk_structure_type_sampler_create_info
		magFilter:    vk_filter(sampler_desc.mag_filter)
		minFilter:    vk_filter(sampler_desc.min_filter)
		mipmapMode:   c_vk_sampler_mipmap_mode_nearest
		addressModeU: vk_address_mode(sampler_desc.wrap_u)
		addressModeV: vk_address_mode(sampler_desc.wrap_v)
		addressModeW: vk_address_mode(sampler_desc.wrap_v)
		borderColor:  c_vk_border_color_float_transparent_black
	}
	sampler := &void(0)
	if vk_create_sampler(vk_state.device, &sampler_info, nil, &sampler) != c_vk_success {
		return descriptor
	}
	descriptor.sampler = sampler
	pool_size := VkDescriptorPoolSize{
		type:            c_vk_descriptor_type_combined_image_sampler
		descriptorCount: u32(1)
	}
	pool_info := VkDescriptorPoolCreateInfo{
		sType:         c_vk_structure_type_descriptor_pool_create_info
		maxSets:       u32(1)
		poolSizeCount: u32(1)
		pPoolSizes:    &void(&pool_size)
	}
	pool := &void(0)
	if vk_create_descriptor_pool(vk_state.device, &pool_info, nil, &pool) != c_vk_success {
		return descriptor
	}
	descriptor.pool = pool
	set_layout :: vk_state.texture_set_layout
	set_info := VkDescriptorSetAllocateInfo{
		sType:              c_vk_structure_type_descriptor_set_allocate_info
		descriptorPool:     pool
		descriptorSetCount: u32(1)
		pSetLayouts:        &void(&set_layout)
	}
	descriptor_set := &void(0)
	if vk_allocate_descriptor_sets(vk_state.device, &set_info, &descriptor_set) != c_vk_success {
		return descriptor
	}
	image_info := VkDescriptorImageInfo{
		sampler:     sampler
		imageView:   texture.vk_view
		imageLayout: c_vk_image_layout_general
	}
	write := VkWriteDescriptorSet{
		sType:           c_vk_structure_type_write_descriptor_set
		dstSet:          descriptor_set
		dstBinding:      u32(0)
		descriptorCount: u32(1)
		descriptorType:  c_vk_descriptor_type_combined_image_sampler
		pImageInfo:      &void(&image_info)
	}
	vk_update_descriptor_sets(vk_state.device, u32(1), &write, u32(0), nil)
	descriptor.descriptor_set = descriptor_set
	return descriptor
}

fn (s &VkState) destroy_texture_descriptor(descriptor VkTextureDescriptor) {
	if descriptor.pool != nil {
		vk_destroy_descriptor_pool(s.device, descriptor.pool, nil)
	}
	if descriptor.sampler != nil {
		vk_destroy_sampler(s.device, descriptor.sampler, nil)
	}
}

fn (c &Context) vk_current_index_buffer() &BufferSlot {
	slot :: c.buffer_slot(c.applied_index_buffer) or { return nil }
	return slot
}

// render_pass_for returns the render pass matching `target`, the single-sample one or the MSAA one, which is
// rebuilt if the sample count changes.
fn (s &VkState) render_pass_for(target &ImageSlot) &void {
	if target.vk_msaa_view == nil {
		return s.render_pass
	}
	samples :: target.desc.sample_count
	if s.msaa_render_pass != nil && s.msaa_render_pass_samples == samples {
		return s.msaa_render_pass
	}
	if s.msaa_render_pass != nil {
		vk_destroy_render_pass(s.device, s.msaa_render_pass, nil)
		s.msaa_render_pass = nil
		s.discard_immediate_pipelines()
	}
	attachments := [
		VkAttachmentDescription{format: c_vk_format_r8g8b8a8_unorm, samples: u32(samples), loadOp: c_vk_attachment_load_op_load, storeOp: c_vk_attachment_store_op_store, stencilLoadOp: c_vk_attachment_load_op_dont_care, stencilStoreOp: c_vk_attachment_store_op_dont_care, initialLayout: c_vk_image_layout_general, finalLayout: c_vk_image_layout_general},
		VkAttachmentDescription{format: c_vk_format_r8g8b8a8_unorm, samples: c_vk_sample_count_1, loadOp: c_vk_attachment_load_op_dont_care, storeOp: c_vk_attachment_store_op_store, stencilLoadOp: c_vk_attachment_load_op_dont_care, stencilStoreOp: c_vk_attachment_store_op_dont_care, initialLayout: c_vk_image_layout_general, finalLayout: c_vk_image_layout_general},
		VkAttachmentDescription{format: c_vk_format_d32_sfloat, samples: u32(samples), loadOp: c_vk_attachment_load_op_load, storeOp: c_vk_attachment_store_op_store, stencilLoadOp: c_vk_attachment_load_op_dont_care, stencilStoreOp: c_vk_attachment_store_op_dont_care, initialLayout: c_vk_image_layout_general, finalLayout: c_vk_image_layout_general},
	]
	color_reference := VkAttachmentReference{
		attachment: u32(0)
		layout:     c_vk_image_layout_general
	}
	resolve_reference := VkAttachmentReference{
		attachment: u32(1)
		layout:     c_vk_image_layout_general
	}
	depth_reference := VkAttachmentReference{
		attachment: u32(2)
		layout:     c_vk_image_layout_general
	}
	subpass := VkSubpassDescription{
		pipelineBindPoint:       c_vk_pipeline_bind_point_graphics
		colorAttachmentCount:    u32(1)
		pColorAttachments:       &void(&color_reference)
		pResolveAttachments:     &void(&resolve_reference)
		pDepthStencilAttachment: &void(&depth_reference)
	}
	render_pass_info := VkRenderPassCreateInfo{
		sType:           c_vk_structure_type_render_pass_create_info
		attachmentCount: u32(3)
		pAttachments:    &void(&attachments[0])
		subpassCount:    u32(1)
		pSubpasses:      &void(&subpass)
	}
	render_pass := &void(0)
	result :: vk_create_render_pass(s.device, &render_pass_info, nil, &render_pass)
	attachments.free()
	if result != c_vk_success {
		return s.render_pass
	}
	s.msaa_render_pass = render_pass
	s.msaa_render_pass_samples = samples
	return render_pass
}

fn (s &VkState) discard_immediate_pipelines() {
	if s.immediate_pipeline_points != nil {
		vk_destroy_pipeline(s.device, s.immediate_pipeline_points, nil)
		s.immediate_pipeline_points = nil
	}
	if s.immediate_pipeline_lines != nil {
		vk_destroy_pipeline(s.device, s.immediate_pipeline_lines, nil)
		s.immediate_pipeline_lines = nil
	}
	if s.immediate_pipeline_triangles != nil {
		vk_destroy_pipeline(s.device, s.immediate_pipeline_triangles, nil)
		s.immediate_pipeline_triangles = nil
	}
}

fn (s &VkState) make_framebuffer(target &ImageSlot) &void {
	views := [3]&void{}
	view_count := 0
	if target.vk_msaa_view != nil {
		views[0] = target.vk_msaa_view
		views[1] = target.vk_view
		view_count = 2
	} else {
		views[0] = target.vk_view
		view_count = 1
	}
	views[view_count] = target.vk_depth_view
	view_count++
	framebuffer_info := VkFramebufferCreateInfo{
		sType:           c_vk_structure_type_framebuffer_create_info
		renderPass:      s.render_pass_for(target)
		attachmentCount: u32(view_count)
		pAttachments:    &void(&views[0])
		width:           u32(target.desc.width)
		height:          u32(target.desc.height)
		layers:          u32(1)
	}
	framebuffer := &void(0)
	if vk_create_framebuffer(s.device, &framebuffer_info, nil, &framebuffer) != c_vk_success {
		return nil
	}
	return framebuffer
}

// vk_scissor returns `rect` as a `VkRect2D`, or the whole `width` x `height` target if `rect` is empty.
fn vk_scissor(rect Rect, width int, height int) VkRect2D {
	if rect.w <= 0 || rect.h <= 0 {
		return VkRect2D{
			extent: VkExtent2D{
				width:  u32(width)
				height: u32(height)
			}
		}
	}
	return VkRect2D{
		offset: VkOffset2D{
			x: rect.x
			y: rect.y
		}
		extent: VkExtent2D{
			width:  u32(rect.w)
			height: u32(rect.h)
		}
	}
}

// backend_draw records and submits one draw of `count` elements at `base` with the current pipeline, buffers and
// uniforms. Elements are u16 indices if an index buffer is set, vertices otherwise.
fn (c &Context) backend_draw(base int, count int) {
	c.vk_flush_immediate() // keeps 2D and 3D in the order they were issued
	vk_state := c.vk_state_of()
	pipeline_slot := c.pipeline_slot(c.applied_pipeline) or { return }
	vertex_slot :: c.buffer_slot(c.applied_vertex_buffer) or { return }
	target := c.image_slot(c.pass_target) or { return }
	if target.vk_view == nil || vertex_slot.vk_buffer == nil {
		return
	}
	texture :: c.vk_current_image()
	is_textured :: pipeline_slot.uv_offset >= 0 && texture != nil && texture.vk_view != nil
	// a pipeline belongs to the render pass and sample count it was built for
	if pipeline_slot.vk_sample_count != target.desc.sample_count {
		c.backend_discard_pipeline(pipeline_slot)
		pipeline_slot.vk_sample_count = target.desc.sample_count
	}
	if is_textured {
		if pipeline_slot.vk_textured_pipeline == nil {
			c.vk_build_pipeline(vk_state, pipeline_slot, true, target) or {
				vk_trace('gfx: vk textured pipeline: ${err.msg()}'@temp)
				return
			}
		}
	} else if pipeline_slot.vk_pipeline == nil {
		c.vk_build_pipeline(vk_state, pipeline_slot, false, target) or {
			vk_trace('gfx: vk pipeline: ${err.msg()}'@temp)
			return
		}
	}
	pipeline :: if is_textured { pipeline_slot.vk_textured_pipeline } else { pipeline_slot.vk_pipeline }
	framebuffer :: vk_state.make_framebuffer(target)
	if framebuffer == nil {
		return
	}
	// the texture descriptor lives until `submit_and_wait` returns
	descriptor := VkTextureDescriptor{}
	if is_textured {
		descriptor = c.vk_make_texture_descriptor(vk_state, texture)
		if descriptor.descriptor_set == nil {
			vk_state.destroy_texture_descriptor(descriptor)
			vk_destroy_framebuffer(vk_state.device, framebuffer, nil)
			return
		}
	}
	width :: target.desc.width
	height :: target.desc.height
	vk_state.begin_commands()
	area :: VkRect2D{
		extent: VkExtent2D{
			width:  u32(width)
			height: u32(height)
		}
	}
	begin_info := VkRenderPassBeginInfo{
		sType:       c_vk_structure_type_render_pass_begin_info
		renderPass:  vk_state.render_pass_for(target)
		framebuffer: framebuffer
		renderArea:  area
	}
	vk_cmd_begin_render_pass(vk_state.command_buffer, &begin_info, c_vk_subpass_contents_inline)
	vk_cmd_bind_pipeline(vk_state.command_buffer, c_vk_pipeline_bind_point_graphics, pipeline)
	if is_textured {
		vk_cmd_bind_descriptor_sets(vk_state.command_buffer, c_vk_pipeline_bind_point_graphics, vk_state.pipeline_layout, u32(0), u32(1), &descriptor.descriptor_set, u32(0), nil)
	}
	// a negative viewport height flips clip space to the top-down convention of the soft and GL backends
	viewport_rect :: c.state.viewport
	viewport_x := f32(0.0)
	viewport_y := f32(0.0)
	viewport_width := f32(width)
	viewport_height := f32(height)
	if viewport_rect.w > 0 && viewport_rect.h > 0 {
		viewport_x = f32(viewport_rect.x)
		viewport_y = f32(viewport_rect.y)
		viewport_width = f32(viewport_rect.w)
		viewport_height = f32(viewport_rect.h)
	}
	viewport := VkViewport{
		x:        viewport_x
		y:        viewport_y + viewport_height
		width:    viewport_width
		height:   -viewport_height
		minDepth: f32(0.0)
		maxDepth: f32(1.0)
	}
	vk_cmd_set_viewport(vk_state.command_buffer, u32(0), u32(1), &viewport)
	scissor_rect :: c.state.scissor
	scissor := vk_scissor(scissor_rect, width, height)
	vk_cmd_set_scissor(vk_state.command_buffer, u32(0), u32(1), &scissor)
	push_constants := [24]f32{}
	mvp :: c.uniforms.mvp
	for i := 0; i < 16; i++ {
		push_constants[i] = mvp.e[i]
	}
	tint :: c.uniforms.tint
	push_constants[16] = f32(tint.r) / 255.0
	push_constants[17] = f32(tint.g) / 255.0
	push_constants[18] = f32(tint.b) / 255.0
	push_constants[19] = f32(tint.a) / 255.0
	if pipeline_slot.color_offset >= 0 {
		push_constants[20] = 1.0 // `opts.x`, the layout has a color attribute
	}
	vk_cmd_push_constants(vk_state.command_buffer, vk_state.pipeline_layout, c_vk_push_constant_stages, u32(0), u32(c_vk_push_constant_size), &push_constants[0])
	vertex_buffer := vertex_slot.vk_buffer
	vertex_offset := u64(0)
	vk_cmd_bind_vertex_buffers(vk_state.command_buffer, u32(0), u32(1), &vertex_buffer, &vertex_offset)
	index_slot :: c.vk_current_index_buffer()
	if index_slot != nil && index_slot.vk_buffer != nil {
		vk_cmd_bind_index_buffer(vk_state.command_buffer, index_slot.vk_buffer, u64(0), c_vk_index_type_uint16)
		vk_cmd_draw_indexed(vk_state.command_buffer, u32(count), u32(1), u32(base), 0, u32(0))
	} else {
		vk_cmd_draw(vk_state.command_buffer, u32(count), u32(1), u32(base), u32(0))
	}
	vk_cmd_end_render_pass(vk_state.command_buffer)
	vk_state.submit_and_wait()
	vk_state.destroy_texture_descriptor(descriptor)
	vk_destroy_framebuffer(vk_state.device, framebuffer, nil)
}

fn (c &Context) backend_dispatch(program &ShaderProgram, slot &ImageSlot) ! {
	vk_state := c.vk_state_of()
	if slot.vk_view == nil {
		return error('gfx: vulkan dispatch target has no image view'@error)
	}
	words := shader_to_spirv_compute(program, c.allocator)
	compute_module :: vk_state.make_shader_module(words)
	words.free()
	if compute_module == nil {
		return error('gfx: vulkan compute shader module creation failed'@error)
	}
	storage_image_binding := VkDescriptorSetLayoutBinding{
		binding:         u32(0)
		descriptorType:  c_vk_descriptor_type_storage_image
		descriptorCount: u32(1)
		stageFlags:      c_vk_shader_stage_compute
	}
	set_layout_info := VkDescriptorSetLayoutCreateInfo{
		sType:        c_vk_structure_type_descriptor_set_layout_create_info
		bindingCount: u32(1)
		pBindings:    &void(&storage_image_binding)
	}
	set_layout := &void(0)
	if vk_create_descriptor_set_layout(vk_state.device, &set_layout_info, nil, &set_layout) != c_vk_success {
		vk_destroy_shader_module(vk_state.device, compute_module, nil)
		return error('gfx: vulkan compute descriptor set layout creation failed'@error)
	}
	layout_info := VkPipelineLayoutCreateInfo{
		sType:          c_vk_structure_type_pipeline_layout_create_info
		setLayoutCount: u32(1)
		pSetLayouts:    &void(&set_layout)
	}
	pipeline_layout := &void(0)
	if vk_create_pipeline_layout(vk_state.device, &layout_info, nil, &pipeline_layout) != c_vk_success {
		vk_destroy_descriptor_set_layout(vk_state.device, set_layout, nil)
		vk_destroy_shader_module(vk_state.device, compute_module, nil)
		return error('gfx: vulkan compute pipeline layout creation failed'@error)
	}
	main_name :: &char('main'.str)
	pipeline_info := VkComputePipelineCreateInfo{
		sType:             c_vk_structure_type_compute_pipeline_create_info
		stage:             VkPipelineShaderStageCreateInfo{
			sType:  c_vk_structure_type_pipeline_shader_stage_create_info
			stage:  c_vk_shader_stage_compute
			module: compute_module
			pName:  main_name
		}
		layout:            pipeline_layout
		basePipelineIndex: -1
	}
	pipeline := &void(0)
	if vk_create_compute_pipelines(vk_state.device, nil, u32(1), &pipeline_info, nil, &pipeline) != c_vk_success {
		vk_destroy_pipeline_layout(vk_state.device, pipeline_layout, nil)
		vk_destroy_descriptor_set_layout(vk_state.device, set_layout, nil)
		vk_destroy_shader_module(vk_state.device, compute_module, nil)
		return error('gfx: vulkan compute pipeline creation failed'@error)
	}
	pool_size := VkDescriptorPoolSize{
		type:            c_vk_descriptor_type_storage_image
		descriptorCount: u32(1)
	}
	pool_info := VkDescriptorPoolCreateInfo{
		sType:         c_vk_structure_type_descriptor_pool_create_info
		maxSets:       u32(1)
		poolSizeCount: u32(1)
		pPoolSizes:    &void(&pool_size)
	}
	pool := &void(0)
	is_pool_created :: vk_create_descriptor_pool(vk_state.device, &pool_info, nil, &pool) == c_vk_success
	set_info := VkDescriptorSetAllocateInfo{
		sType:              c_vk_structure_type_descriptor_set_allocate_info
		descriptorPool:     pool
		descriptorSetCount: u32(1)
		pSetLayouts:        &void(&set_layout)
	}
	descriptor_set := &void(0)
	if !is_pool_created || vk_allocate_descriptor_sets(vk_state.device, &set_info, &descriptor_set) != c_vk_success {
		if is_pool_created {
			vk_destroy_descriptor_pool(vk_state.device, pool, nil)
		}
		vk_destroy_pipeline(vk_state.device, pipeline, nil)
		vk_destroy_pipeline_layout(vk_state.device, pipeline_layout, nil)
		vk_destroy_descriptor_set_layout(vk_state.device, set_layout, nil)
		vk_destroy_shader_module(vk_state.device, compute_module, nil)
		return error('gfx: vulkan compute descriptor set allocation failed'@error)
	}
	image_info := VkDescriptorImageInfo{
		imageView:   slot.vk_view
		imageLayout: c_vk_image_layout_general
	}
	write := VkWriteDescriptorSet{
		sType:           c_vk_structure_type_write_descriptor_set
		dstSet:          descriptor_set
		dstBinding:      u32(0)
		descriptorCount: u32(1)
		descriptorType:  c_vk_descriptor_type_storage_image
		pImageInfo:      &void(&image_info)
	}
	vk_update_descriptor_sets(vk_state.device, u32(1), &write, u32(0), nil)
	vk_state.begin_commands()
	vk_cmd_bind_pipeline(vk_state.command_buffer, c_vk_pipeline_bind_point_compute, pipeline)
	vk_cmd_bind_descriptor_sets(vk_state.command_buffer, c_vk_pipeline_bind_point_compute, pipeline_layout, u32(0), u32(1), &descriptor_set, u32(0), nil)
	vk_cmd_dispatch(vk_state.command_buffer, u32(slot.desc.width), u32(slot.desc.height), u32(1))
	vk_state.submit_and_wait()
	vk_destroy_descriptor_pool(vk_state.device, pool, nil)
	vk_destroy_pipeline(vk_state.device, pipeline, nil)
	vk_destroy_pipeline_layout(vk_state.device, pipeline_layout, nil)
	vk_destroy_descriptor_set_layout(vk_state.device, set_layout, nil)
	vk_destroy_shader_module(vk_state.device, compute_module, nil)
}

// immediate_pipeline returns the cached pos2 + col4 immediate pipeline for `topology`, built on first use.
fn (s &VkState) immediate_pipeline(topology u32, target &ImageSlot) &void {
	if s.immediate_pipeline_samples != target.desc.sample_count {
		s.discard_immediate_pipelines()
		s.immediate_pipeline_samples = target.desc.sample_count
	}
	if topology == c_vk_primitive_topology_point_list {
		if s.immediate_pipeline_points == nil {
			s.immediate_pipeline_points = s.create_immediate_pipeline(topology, target)
		}
		return s.immediate_pipeline_points
	}
	if topology == c_vk_primitive_topology_line_list {
		if s.immediate_pipeline_lines == nil {
			s.immediate_pipeline_lines = s.create_immediate_pipeline(topology, target)
		}
		return s.immediate_pipeline_lines
	}
	if s.immediate_pipeline_triangles == nil {
		s.immediate_pipeline_triangles = s.create_immediate_pipeline(topology, target)
	}
	return s.immediate_pipeline_triangles
}

// create_immediate_pipeline returns a new pos2 + col4 pipeline for `topology` without depth test, or `nil`.
fn (s &VkState) create_immediate_pipeline(topology u32, target &ImageSlot) &void {
	return s.create_pipeline(.float2, 0, .float4, 8, -1, 24, topology, nil, false, false, .always, target.desc.sample_count, s.render_pass_for(target)) or { return nil }
}

// vk_pixel_ortho returns the matrix mapping top-down pixel space (0,0)-(`width`,`height`) to Vulkan clip space, y
// points down in both.
fn vk_pixel_ortho(width int, height int) Mat4 {
	ortho := mat4_identity()
	ortho.e[0] = 2.0 / f32(width)
	ortho.e[5] = 2.0 / f32(height)
	ortho.e[12] = -1.0
	ortho.e[13] = -1.0
	return ortho
}

// vk_draw_immediate adds `vertex_count` vertices of interleaved f32 x,y,r,g,b,a in pixel space to the batch for
// `topology`.
fn (c &Context) vk_draw_immediate(topology u32, vertices []f32, vertex_count int) {
	vk_state := c.vk_state_of()
	// one submit per primitive would wait on the queue per glyph pixel, so the batch grows until topology, clip
	// state or pass changes
	scissor_rect :: c.state.scissor
	viewport_rect :: c.state.viewport
	if vk_state.immediate_vertex_count > 0
		&& (vk_state.immediate_topology != topology || vk_state.immediate_batch_scissor != scissor_rect || vk_state.immediate_batch_viewport != viewport_rect) {
		c.vk_flush_immediate()
	}
	vk_state.immediate_topology = topology
	vk_state.immediate_batch_scissor = scissor_rect
	vk_state.immediate_batch_viewport = viewport_rect
	for i := 0; i < vertex_count * 6; i++ {
		vk_state.immediate_vertices << vertices[i]
	}
	vk_state.immediate_vertex_count += vertex_count
	if vk_state.immediate_vertex_count >= c_vk_immediate_batch_max_vertices {
		c.vk_flush_immediate()
	}
}

fn (c &Context) vk_flush_immediate() {
	vk_state := c.vk_state_of()
	if vk_state.immediate_vertex_count == 0 {
		return
	}
	vertex_count :: vk_state.immediate_vertex_count
	topology :: vk_state.immediate_topology
	vertices :: vk_state.immediate_vertices
	vk_state.immediate_vertex_count = 0
	c.vk_submit_immediate(topology, vertices, vertex_count)
	vk_state.immediate_vertices.len = 0 // keep the memory, the next batch fills it again
}

fn (c &Context) vk_submit_immediate(topology u32, vertices []f32, vertex_count int) {
	vk_state := c.vk_state_of()
	target := c.image_slot(c.pass_target) or { return }
	if target.vk_view == nil {
		return
	}
	pipeline :: vk_state.immediate_pipeline(topology, target)
	if pipeline == nil {
		return
	}
	size :: u64(vertex_count * 6 * 4)
	host_buffer :: c.vk_make_host_buffer(vk_state, size, c_vk_buffer_usage_vertex_buffer | c_vk_buffer_usage_transfer_dst) or {
		return
	}
	mapped := &void(0)
	vk_map_memory(vk_state.device, host_buffer.memory, u64(0), size, u32(0), &mapped)
	mem.memcpy(mapped, vertices.data, isize(int(size)))
	vk_unmap_memory(vk_state.device, host_buffer.memory)
	framebuffer :: vk_state.make_framebuffer(target)
	if framebuffer == nil {
		vk_destroy_buffer(vk_state.device, host_buffer.buffer, nil)
		vk_free_memory(vk_state.device, host_buffer.memory, nil)
		return
	}
	width :: target.desc.width
	height :: target.desc.height
	vk_state.begin_commands()
	area :: VkRect2D{
		extent: VkExtent2D{
			width:  u32(width)
			height: u32(height)
		}
	}
	begin_info := VkRenderPassBeginInfo{
		sType:       c_vk_structure_type_render_pass_begin_info
		renderPass:  vk_state.render_pass_for(target)
		framebuffer: framebuffer
		renderArea:  area
	}
	vk_cmd_begin_render_pass(vk_state.command_buffer, &begin_info, c_vk_subpass_contents_inline)
	vk_cmd_bind_pipeline(vk_state.command_buffer, c_vk_pipeline_bind_point_graphics, pipeline)
	// the viewport is not flipped, `vk_pixel_ortho` already matches y-down clip space
	viewport := VkViewport{
		width:    f32(width)
		height:   f32(height)
		minDepth: f32(0.0)
		maxDepth: f32(1.0)
	}
	vk_cmd_set_viewport(vk_state.command_buffer, u32(0), u32(1), &viewport)
	scissor_rect :: vk_state.immediate_batch_scissor
	scissor := vk_scissor(scissor_rect, width, height)
	vk_cmd_set_scissor(vk_state.command_buffer, u32(0), u32(1), &scissor)
	push_constants := [24]f32{}
	ortho :: vk_pixel_ortho(width, height)
	for i := 0; i < 16; i++ {
		push_constants[i] = ortho.e[i]
	}
	push_constants[16] = f32(1.0)
	push_constants[17] = f32(1.0)
	push_constants[18] = f32(1.0)
	push_constants[19] = f32(1.0)
	push_constants[20] = 1.0 // `opts.x`, the immediate-mode vertices carry a color
	vk_cmd_push_constants(vk_state.command_buffer, vk_state.pipeline_layout, c_vk_push_constant_stages, u32(0), u32(c_vk_push_constant_size), &push_constants[0])
	vertex_buffer := host_buffer.buffer
	vertex_offset := u64(0)
	vk_cmd_bind_vertex_buffers(vk_state.command_buffer, u32(0), u32(1), &vertex_buffer, &vertex_offset)
	vk_cmd_draw(vk_state.command_buffer, u32(vertex_count), u32(1), u32(0), u32(0))
	vk_cmd_end_render_pass(vk_state.command_buffer)
	vk_state.submit_and_wait()
	vk_destroy_framebuffer(vk_state.device, framebuffer, nil)
	vk_destroy_buffer(vk_state.device, host_buffer.buffer, nil)
	vk_free_memory(vk_state.device, host_buffer.memory, nil)
}

// backend_draw_geometry adds `vertex_count` pixel space x,y,r,g,b,a vertices of `vertices` to the 2D batch.
fn (c &Context) backend_draw_geometry(topology PrimitiveType, vertices []f32, vertex_count int) {
	c.vk_draw_immediate(vk_topology(topology), vertices, vertex_count)
}
