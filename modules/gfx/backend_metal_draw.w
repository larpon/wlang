// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

fn mtl_vertex_format(format VertexFormat) u64 {
	return match format {
		.float1 { c_mtl_vertex_format_float }
		.float2 { c_mtl_vertex_format_float2 }
		.float3 { c_mtl_vertex_format_float3 }
		.float4 { c_mtl_vertex_format_float4 }
		.ubyte4n { c_mtl_vertex_format_uchar4_normalized }
	}
}

fn mtl_compare_function(compare CompareFunc) u64 {
	return match compare {
		.never { u64(0) }
		.less { u64(1) }
		.equal { u64(2) }
		.less_equal { u64(3) }
		.greater { u64(4) }
		.not_equal { u64(5) }
		.greater_equal { u64(6) }
		.always { u64(7) }
	}
}

fn mtl_address_mode(wrap Wrap) u64 {
	return match wrap {
		.clamp_to_edge { u64(0) }
		.repeat { u64(2) }
		.mirrored_repeat { u64(3) }
	}
}

fn mtl_primitive_type(primitive PrimitiveType) u64 {
	return match primitive {
		.points { c_mtl_primitive_point }
		.lines { c_mtl_primitive_line }
		.triangles { c_mtl_primitive_triangle }
	}
}

// mtl_pixel_ortho returns a matrix mapping top-down pixel space `width` x `height` to Metal clip space with y up, so
// pixel 0,0 is the top left.
fn mtl_pixel_ortho(width int, height int) Mat4 {
	ortho := mat4_identity()
	ortho.e[0] = 2.0 / f32(width)
	ortho.e[5] = -2.0 / f32(height)
	ortho.e[12] = -1.0
	ortho.e[13] = 1.0
	return ortho
}

fn mtl_pipeline_layout(pipeline &PipelineSlot) MetalVertexLayout {
	return MetalVertexLayout{
		stride:          pipeline.stride
		position_format: pipeline.position_format
		position_offset: pipeline.position_offset
		color_format:    pipeline.color_format
		color_offset:    pipeline.color_offset
		uv_offset:       pipeline.uv_offset
	}
}

// mtl_fragment_program returns the compiled fragment program of the shader of `pipeline`, or `nil` for the builtin
// shader.
fn (c &Context) mtl_fragment_program(pipeline &PipelineSlot) &ShaderProgram {
	slot :: c.shader_slot(pipeline.shader) or { return nil }
	if slot.program.valid && slot.program.kind == .fragment {
		return &slot.program
	}
	return nil
}

// mtl_make_library returns a new `MTLLibrary` compiled from MSL `source` and frees `source`. It needs an autorelease
// pool.
fn (c &Context) mtl_make_library(source string) !&void {
	m :: c.mtl_state()
	o :: &m.objc
	error_object := &void(nil)
	library :: o.send_ptr_ptr_ptr(m.device, o.sel('newLibraryWithSource:options:error:'), o.ns_string(source), nil, &void(&error_object))
	c.allocator.free(source.str)
	if library == nil {
		return error('gfx: compiling MSL failed: ${o.error_message(error_object, context.temp_allocator)}'@error)
	}
	return library
}

// mtl_make_render_pipeline returns a new `MTLRenderPipelineState` drawing vertices of `layout` with fragment program
// `program`, or the builtin color shader if `nil`, into a target with `sample_count` samples. It blends with source
// alpha, like the other backends, and has a depth attachment.
fn (c &Context) mtl_make_render_pipeline(program &ShaderProgram, layout MetalVertexLayout, is_textured bool, sample_count int) !&void {
	m := c.mtl_state()
	o := &m.objc
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	has_color :: layout.color_offset >= 0
	has_uv :: layout.uv_offset >= 0
	library :: c.mtl_make_library(shader_to_msl_pipeline(program, has_color, has_uv, is_textured, c.allocator))!
	vertex_fn :: o.send_ptr(library, o.sel('newFunctionWithName:'), o.ns_string('vs_main'))
	fragment_fn :: o.send_ptr(library, o.sel('newFunctionWithName:'), o.ns_string('fs_main'))
	descriptor :: o.send(o.send(o.class_of('MTLRenderPipelineDescriptor'), o.sel('alloc')), o.sel('init'))
	o.send_ptr(descriptor, o.sel('setVertexFunction:'), vertex_fn)
	o.send_ptr(descriptor, o.sel('setFragmentFunction:'), fragment_fn)
	vertex_descriptor :: o.send(o.class_of('MTLVertexDescriptor'), o.sel('vertexDescriptor'))
	attributes :: o.send(vertex_descriptor, o.sel('attributes'))
	m.set_vertex_attribute(attributes, 0, mtl_vertex_format(layout.position_format), layout.position_offset)
	if has_color {
		m.set_vertex_attribute(attributes, 1, mtl_vertex_format(layout.color_format), layout.color_offset)
	}
	if has_uv {
		m.set_vertex_attribute(attributes, 2, c_mtl_vertex_format_float2, layout.uv_offset)
	}
	buffer_layout :: o.send_u64(o.send(vertex_descriptor, o.sel('layouts')), o.sel('objectAtIndexedSubscript:'), 0)
	o.send_u64(buffer_layout, o.sel('setStride:'), u64(layout.stride))
	o.send_u64(buffer_layout, o.sel('setStepFunction:'), c_mtl_step_function_per_vertex)
	o.send_ptr(descriptor, o.sel('setVertexDescriptor:'), vertex_descriptor)
	color :: o.send_u64(o.send(descriptor, o.sel('colorAttachments')), o.sel('objectAtIndexedSubscript:'), 0)
	o.send_u64(color, o.sel('setPixelFormat:'), c_mtl_pixel_format_rgba8)
	o.send_bool(color, o.sel('setBlendingEnabled:'), i8(1))
	o.send_u64(color, o.sel('setSourceRGBBlendFactor:'), c_mtl_blend_factor_source_alpha)
	o.send_u64(color, o.sel('setDestinationRGBBlendFactor:'), c_mtl_blend_factor_one_minus_source_alpha)
	o.send_u64(color, o.sel('setSourceAlphaBlendFactor:'), c_mtl_blend_factor_one)
	o.send_u64(color, o.sel('setDestinationAlphaBlendFactor:'), c_mtl_blend_factor_one_minus_source_alpha)
	o.send_u64(descriptor, o.sel('setDepthAttachmentPixelFormat:'), c_mtl_pixel_format_depth32)
	// `rasterSampleCount` replaces `sampleCount` in macOS 10.15
	o.send_u64(descriptor, o.sel(if m.has_raster_sample_count { 'setRasterSampleCount:' } else { 'setSampleCount:' }), u64(sample_count))
	error_object := &void(nil)
	state :: o.send_ptr_ptr(m.device, o.sel('newRenderPipelineStateWithDescriptor:error:'), descriptor, &void(&error_object))
	pipeline_error :: if state == nil { o.error_message(error_object, context.temp_allocator) } else { '' }
	m.release(descriptor)
	m.release(fragment_fn)
	m.release(vertex_fn)
	m.release(library)
	if state == nil {
		return error('gfx: creating the Metal render pipeline failed: ${pipeline_error}'@error)
	}
	return state
}

// set_vertex_attribute sets attribute `index` of `MTLVertexAttributeDescriptorArray` `attributes` to `format` at byte
// `offset` of vertex buffer 0.
fn (m &MetalState) set_vertex_attribute(attributes &void, index int, format u64, offset int) {
	o :: &m.objc
	attribute :: o.send_u64(attributes, o.sel('objectAtIndexedSubscript:'), u64(index))
	o.send_u64(attribute, o.sel('setFormat:'), format)
	o.send_u64(attribute, o.sel('setOffset:'), u64(offset))
	o.send_u64(attribute, o.sel('setBufferIndex:'), 0)
}

// mtl_depth_state returns the `MTLDepthStencilState` of `compare` with depth writes if `is_write`, built on first use.
fn (c &Context) mtl_depth_state(compare CompareFunc, is_write bool) &void {
	m := c.mtl_state()
	index :: int(compare) * 2 + (if is_write { 1 } else { 0 })
	if m.depth_states[index] == nil {
		o := &m.objc
		descriptor :: o.send(o.send(o.class_of('MTLDepthStencilDescriptor'), o.sel('alloc')), o.sel('init'))
		o.send_u64(descriptor, o.sel('setDepthCompareFunction:'), mtl_compare_function(compare))
		o.send_bool(descriptor, o.sel('setDepthWriteEnabled:'), if is_write { i8(1) } else { i8(0) })
		m.depth_states[index] = o.send_ptr(m.device, o.sel('newDepthStencilStateWithDescriptor:'), descriptor)
		m.release(descriptor)
	}
	return m.depth_states[index]
}

// mtl_sampler_state returns the `MTLSamplerState` of the applied sampler, or of the default `SamplerDesc`, built on
// first use.
fn (c &Context) mtl_sampler_state() &void {
	m := c.mtl_state()
	sampler_desc := SamplerDesc{}
	sampler_slot :: c.sampler_slot(c.applied_sampler) or { nil }
	if sampler_slot != nil {
		sampler_desc = sampler_slot.desc
	}
	index :: ((int(sampler_desc.min_filter) * 2 + int(sampler_desc.mag_filter)) * 3 + int(sampler_desc.wrap_u)) * 3 + int(sampler_desc.wrap_v)
	if m.sampler_states[index] == nil {
		o := &m.objc
		descriptor :: o.send(o.send(o.class_of('MTLSamplerDescriptor'), o.sel('alloc')), o.sel('init'))
		// `MTLSamplerMinMagFilter` has the values of `Filter`
		o.send_u64(descriptor, o.sel('setMinFilter:'), u64(sampler_desc.min_filter))
		o.send_u64(descriptor, o.sel('setMagFilter:'), u64(sampler_desc.mag_filter))
		o.send_u64(descriptor, o.sel('setSAddressMode:'), mtl_address_mode(sampler_desc.wrap_u))
		o.send_u64(descriptor, o.sel('setTAddressMode:'), mtl_address_mode(sampler_desc.wrap_v))
		m.sampler_states[index] = o.send_ptr(m.device, o.sel('newSamplerStateWithDescriptor:'), descriptor)
		m.release(descriptor)
	}
	return m.sampler_states[index]
}

// mtl_apply_viewport sets the viewport of the encoder to the top-down pixel rectangle `viewport`, a zero size is the
// whole `target`, and the scissor rectangle to the scissor of the draw state inside `target`.
fn (c &Context) mtl_apply_viewport(target &ImageSlot, viewport Rect) {
	m :: c.mtl_state()
	o :: &m.objc
	metal_viewport := MetalViewport{
		width:  f64(target.desc.width)
		height: f64(target.desc.height)
		zfar:   1.0
	}
	if viewport.w > 0 && viewport.h > 0 {
		metal_viewport.x = f64(viewport.x)
		metal_viewport.y = f64(viewport.y)
		metal_viewport.width = f64(viewport.w)
		metal_viewport.height = f64(viewport.h)
	}
	// the array forms of the setters take their structs by pointer
	o.send_ptr_u64(m.encoder, o.sel('setViewports:count:'), &void(&metal_viewport), 1)
	left := 0
	top := 0
	right := target.desc.width
	bottom := target.desc.height
	scissor :: c.state.scissor
	if scissor.w > 0 && scissor.h > 0 {
		// Metal needs the scissor rectangle inside the target
		left = mtl_clamp(scissor.x, 0, target.desc.width)
		top = mtl_clamp(scissor.y, 0, target.desc.height)
		right = mtl_clamp(scissor.x + scissor.w, left, target.desc.width)
		bottom = mtl_clamp(scissor.y + scissor.h, top, target.desc.height)
	}
	scissor_rect := MetalScissorRect{
		x:      u64(left)
		y:      u64(top)
		width:  u64(right - left)
		height: u64(bottom - top)
	}
	o.send_ptr_u64(m.encoder, o.sel('setScissorRects:count:'), &void(&scissor_rect), 1)
}

fn mtl_clamp(value int, low int, high int) int {
	if value < low {
		return low
	}
	if value > high {
		return high
	}
	return value
}

// backend_draw encodes a draw of `count` vertices or indices from `base` with the applied pipeline, bindings and
// uniforms. The render pipeline state of the pipeline is built on its first draw.
fn (c &Context) backend_draw(base int, count int) {
	m := c.mtl_state()
	o := &m.objc
	if m.encoder == nil {
		return
	}
	pipeline := c.pipeline_slot(c.applied_pipeline) or { return }
	vertex_buffer :: c.buffer_slot(c.applied_vertex_buffer) or { return }
	target :: c.image_slot(c.pass_target) or { return }
	image :: c.image_slot(c.applied_image) or { nil }
	program :: c.mtl_fragment_program(pipeline)
	// a translated fragment shader always has the texture, the builtin one only with uvs and an image
	is_textured :: program != nil || (pipeline.uv_offset >= 0 && image != nil)
	sample_count :: target.desc.sample_count
	if pipeline.mtl_sample_count != sample_count {
		c.backend_discard_pipeline(pipeline)
		pipeline.mtl_sample_count = sample_count
	}
	state := if is_textured { pipeline.mtl_textured_pipeline } else { pipeline.mtl_pipeline }
	if state == nil {
		state = c.mtl_make_render_pipeline(program, mtl_pipeline_layout(pipeline), is_textured, sample_count) or {
			return
		}
		if is_textured {
			pipeline.mtl_textured_pipeline = state
		} else {
			pipeline.mtl_pipeline = state
		}
	}
	pool :: o.pool_push()
	o.send_ptr(m.encoder, o.sel('setRenderPipelineState:'), state)
	o.send_ptr(m.encoder, o.sel('setDepthStencilState:'), c.mtl_depth_state(pipeline.depth_compare, pipeline.depth_write))
	c.mtl_apply_viewport(target, c.state.viewport)
	o.send_ptr_u64_u64(m.encoder, o.sel('setVertexBuffer:offset:atIndex:'), vertex_buffer.mtl_buffer, 0, 0)
	mvp := c.uniforms.mvp
	o.send_ptr_u64_u64(m.encoder, o.sel('setVertexBytes:length:atIndex:'), &void(&mvp.e[0]), 16 * 4, 1)
	tint :: c.uniforms.tint
	tint_values := [4]f32{f32(tint.r) / 255.0, f32(tint.g) / 255.0, f32(tint.b) / 255.0, f32(tint.a) / 255.0}
	o.send_ptr_u64_u64(m.encoder, o.sel('setFragmentBytes:length:atIndex:'), &void(&tint_values[0]), 4 * 4, 0)
	if is_textured {
		texture :: if image != nil { image.mtl_texture } else { m.white_texture }
		o.send_ptr_u64(m.encoder, o.sel('setFragmentTexture:atIndex:'), texture, 0)
		o.send_ptr_u64(m.encoder, o.sel('setFragmentSamplerState:atIndex:'), c.mtl_sampler_state(), 0)
	}
	primitive :: mtl_primitive_type(pipeline.primitive)
	index_buffer :: c.buffer_slot(c.applied_index_buffer) or { nil }
	if index_buffer != nil {
		index_bytes :: 2
		indices := index_buffer.mtl_buffer
		offset := u64(base * index_bytes)
		if offset % u64(4) != u64(0) {
			// Metal on macOS reads indices from 4 byte aligned offsets, the indices are copied to a pass buffer
			contents :: &u8(o.send(indices, o.sel('contents')))
			indices = o.send_ptr_u64_u64(m.device, o.sel('newBufferWithBytes:length:options:'), &void(contents + offset), u64(count * index_bytes), c_mtl_resource_storage_mode_shared)
			if indices == nil {
				o.pool_pop(pool)
				return
			}
			m.pass_buffers << indices
			offset = 0
		}
		o.send_draw_indexed(m.encoder, o.sel('drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:'), primitive, u64(count), c_mtl_index_type_uint16, indices, offset)
	} else {
		o.send_u64_u64_u64(m.encoder, o.sel('drawPrimitives:vertexStart:vertexCount:'), primitive, u64(base), u64(count))
	}
	o.pool_pop(pool)
}

// backend_dispatch runs compute shader `program` for all pixels of `slot` in thread groups of 8 x 8 and waits for it.
fn (c &Context) backend_dispatch(program &ShaderProgram, slot &ImageSlot) ! {
	m := c.mtl_state()
	o := &m.objc
	msl :: shader_to_msl_compute(program, c.allocator)
	if msl == '' {
		return error('gfx: metal could not translate the compute shader to MSL'@error)
	}
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	library :: c.mtl_make_library(msl)!
	function :: o.send_ptr(library, o.sel('newFunctionWithName:'), o.ns_string('cs_main'))
	error_object := &void(nil)
	state :: o.send_ptr_ptr(m.device, o.sel('newComputePipelineStateWithFunction:error:'), function, &void(&error_object))
	m.release(function)
	m.release(library)
	if state == nil {
		return error('gfx: creating the Metal compute pipeline failed: ${o.error_message(error_object, context.temp_allocator)}'@error)
	}
	command_buffer :: o.send(m.queue, o.sel('commandBuffer'))
	encoder :: o.send(command_buffer, o.sel('computeCommandEncoder'))
	o.send_ptr(encoder, o.sel('setComputePipelineState:'), state)
	o.send_ptr_u64(encoder, o.sel('setTexture:atIndex:'), slot.mtl_texture, 0)
	group_count := MetalSize{
		width:  u64((slot.desc.width + c_mtl_compute_group_size - 1) / c_mtl_compute_group_size)
		height: u64((slot.desc.height + c_mtl_compute_group_size - 1) / c_mtl_compute_group_size)
		depth:  1
	}
	group_size := MetalSize{
		width:  u64(c_mtl_compute_group_size)
		height: u64(c_mtl_compute_group_size)
		depth:  1
	}
	args := [c_objc_invoke_args_max]&void{&void(&group_count), &void(&group_size)}
	o.invoke(encoder, 'dispatchThreadgroups:threadsPerThreadgroup:', args, 2)
	o.send(encoder, o.sel('endEncoding'))
	o.send(command_buffer, o.sel('commit'))
	o.send(command_buffer, o.sel('waitUntilCompleted'))
	m.release(state)
	if o.get_u64(command_buffer, o.sel('status')) == c_mtl_command_buffer_status_error {
		return error('gfx: the Metal compute command buffer failed'@error)
	}
}

// backend_draw_geometry draws `vertex_count` pixel space x,y,r,g,b,a vertices of `vertices` with the builtin color
// shader, without depth test. The vertex buffer lives until `backend_end_pass`.
fn (c &Context) backend_draw_geometry(topology PrimitiveType, vertices []f32, vertex_count int) {
	m := c.mtl_state()
	o := &m.objc
	if m.encoder == nil || vertex_count <= 0 {
		return
	}
	target :: c.image_slot(c.pass_target) or { return }
	sample_count :: target.desc.sample_count
	if m.geometry_pipeline == nil || m.geometry_sample_count != sample_count {
		m.release(m.geometry_pipeline)
		m.geometry_pipeline = nil
		layout :: MetalVertexLayout{
			stride:          c_geometry_2d_vertex_floats * 4
			position_format: .float2
			position_offset: 0
			color_format:    .float4
			color_offset:    2 * 4
			uv_offset:       -1
		}
		m.geometry_pipeline = c.mtl_make_render_pipeline(nil, layout, false, sample_count) or { return }
		m.geometry_sample_count = sample_count
	}
	pool :: o.pool_push()
	buffer :: o.send_ptr_u64_u64(m.device, o.sel('newBufferWithBytes:length:options:'), vertices.data, u64(vertex_count * c_geometry_2d_vertex_floats * 4), c_mtl_resource_storage_mode_shared)
	if buffer == nil {
		o.pool_pop(pool)
		return
	}
	m.pass_buffers << buffer
	o.send_ptr(m.encoder, o.sel('setRenderPipelineState:'), m.geometry_pipeline)
	o.send_ptr(m.encoder, o.sel('setDepthStencilState:'), c.mtl_depth_state(.always, false))
	c.mtl_apply_viewport(target, Rect{})
	o.send_ptr_u64_u64(m.encoder, o.sel('setVertexBuffer:offset:atIndex:'), buffer, 0, 0)
	ortho := mtl_pixel_ortho(target.desc.width, target.desc.height)
	o.send_ptr_u64_u64(m.encoder, o.sel('setVertexBytes:length:atIndex:'), &void(&ortho.e[0]), 16 * 4, 1)
	white_tint := [4]f32{1.0, 1.0, 1.0, 1.0}
	o.send_ptr_u64_u64(m.encoder, o.sel('setFragmentBytes:length:atIndex:'), &void(&white_tint[0]), 4 * 4, 0)
	o.send_u64_u64_u64(m.encoder, o.sel('drawPrimitives:vertexStart:vertexCount:'), mtl_primitive_type(topology), 0, u64(vertex_count))
	o.pool_pop(pool)
}
