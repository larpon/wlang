// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

c_max_pipeline_attributes :: 8

pub enum BufferUsage {
	vertex
	index
}

pub enum PrimitiveType {
	points
	lines
	triangles
}

// CompareFunc is the depth test of a pipeline.
pub enum CompareFunc {
	always
	never
	less
	less_equal
	greater
	greater_equal
	equal
	not_equal
}

// VertexFormat is the memory layout of one vertex attribute.
pub enum VertexFormat {
	float1
	float2
	float3
	float4
	ubyte4n // 4 x u8, normalized to 0.0-1.0
}

// AttrSemantic selects the `draw` input a vertex attribute feeds.
pub enum AttrSemantic {
	position
	color
	uv
}

// VertexAttr is one vertex attribute of a pipeline layout.
pub struct VertexAttr {
	format   VertexFormat
	semantic AttrSemantic
}

// pos2 returns a 2 component `f32` position attribute.
pub fn pos2() VertexAttr {
	return VertexAttr{
		format:   .float2
		semantic: .position
	}
}

// pos3 returns a 3 component `f32` position attribute.
pub fn pos3() VertexAttr {
	return VertexAttr{
		format:   .float3
		semantic: .position
	}
}

// pos4 returns a 4 component `f32` position attribute.
pub fn pos4() VertexAttr {
	return VertexAttr{
		format:   .float4
		semantic: .position
	}
}

// col4 returns a 4 component `f32` color attribute.
pub fn col4() VertexAttr {
	return VertexAttr{
		format:   .float4
		semantic: .color
	}
}

// col4b returns a 4 x u8 normalized color attribute.
pub fn col4b() VertexAttr {
	return VertexAttr{
		format:   .ubyte4n
		semantic: .color
	}
}

// uv2 returns a 2 component `f32` texture coordinate attribute.
pub fn uv2() VertexAttr {
	return VertexAttr{
		format:   .float2
		semantic: .uv
	}
}

// vertex_format_size returns the byte size of `format`.
pub fn vertex_format_size(format VertexFormat) int {
	return match format {
		.float1 { 4 }
		.float2 { 8 }
		.float3 { 12 }
		.float4 { 16 }
		.ubyte4n { 4 }
	}
}

// Buffer is a handle to a buffer resource in a `Context`. A zero `Buffer` is invalid.
pub struct Buffer {
	id u32
}

// Shader is a handle to a shader resource in a `Context`. A zero `Shader` is invalid.
pub struct Shader {
	id u32
}

// Pipeline is a handle to a pipeline resource in a `Context`. A zero `Pipeline` is invalid.
pub struct Pipeline {
	id u32
}

// BufferDesc configures `make_buffer`.
@[params]
pub struct BufferDesc {
	usage BufferUsage = .vertex
	size  int // byte size of the buffer and of `data` if given
	data  &void // optional initial content, copied into the buffer
	label string
}

// BufferSlot is one preallocated buffer pool entry.
struct BufferSlot {
	generation  u16
	state       ResourceState
	desc        BufferDesc
	data        &u8 // soft backend memory
	gl_buffer   u32
	vk_buffer   &void
	vk_memory   &void
	wgpu_buffer &void
	dx_buffer   &void // ID3D12Resource
	mtl_buffer  &void // `MTLBuffer`
}

// ShaderDesc configures `make_shader`.
@[params]
pub struct ShaderDesc {
	source string // WSL source, '' selects the builtin vertex color shader
	label  string
}

// ShaderSlot is one preallocated shader pool entry.
struct ShaderSlot {
	generation         u16
	state              ResourceState
	desc               ShaderDesc
	program            ShaderProgram // compiled WSL bytecode, valid if `desc.source != ''`
	gl_program         u32
	wgpu_wgsl          string // translated fragment function, '' for the builtin shader
	vk_fragment_module &void // translated SPIR-V fragment
	dx_ps_hlsl         string // translated pixel function, '' for the builtin shader
}

// PipelineDesc configures `make_pipeline`.
@[params]
pub struct PipelineDesc {
	shader        Shader
	layout        []VertexAttr // tightly packed vertex attributes in buffer order, like `pos3()`, `col4()`, `uv2()`
	primitive     PrimitiveType = .triangles
	depth_write   bool
	depth_compare CompareFunc = .always
	label         string
}

// PipelineSlot is one preallocated pipeline pool entry. A `-1` attribute byte offset marks an absent attribute.
struct PipelineSlot {
	generation             u16
	state                  ResourceState
	shader                 Shader
	stride                 int
	position_format        VertexFormat
	position_offset        int
	color_format           VertexFormat
	color_offset           int
	uv_offset              int
	primitive              PrimitiveType
	depth_write            bool
	depth_compare          CompareFunc
	vk_pipeline            &void // built lazily
	vk_textured_pipeline   &void // built on the first textured draw
	vk_sample_count        int // of `vk_pipeline` and `vk_textured_pipeline`
	wgpu_pipeline          &void // built lazily
	wgpu_textured_pipeline &void // built on the first textured draw
	wgpu_sample_count      int // of `wgpu_pipeline` and `wgpu_textured_pipeline`
	wgpu_bind_group        &void // bind group of the shared uniform buffer
	dx_pipeline            &void // PSO, built lazily
	mtl_pipeline           &void // `MTLRenderPipelineState`, built lazily
	mtl_textured_pipeline  &void // built on the first textured draw
	mtl_sample_count       int // of `mtl_pipeline` and `mtl_textured_pipeline`
}

// Uniforms is the uniform data `draw` reads. An unset `mvp` is the zero matrix and draws nothing,
// `begin_pass` resets it to the identity.
@[params]
pub struct Uniforms {
	mvp  Mat4
	tint Color = Color{
		r: 255
		g: 255
		b: 255
		a: 255
	}
}

// Filter is a texture sampling filter.
pub enum Filter {
	nearest
	linear
}

// Wrap maps texture coordinates outside 0.0-1.0 onto the texture.
pub enum Wrap {
	repeat
	clamp_to_edge
	mirrored_repeat
}

// Sampler is a handle to a sampler resource in a `Context`. A zero `Sampler` is invalid.
pub struct Sampler {
	id u32
}

// SamplerDesc configures `make_sampler`.
@[params]
pub struct SamplerDesc {
	mag_filter Filter = .nearest // filter of the soft backend, which has no mipmaps
	min_filter Filter = .nearest
	wrap_u     Wrap = .repeat
	wrap_v     Wrap = .repeat
	label      string
}

// SamplerSlot is one preallocated sampler pool entry.
struct SamplerSlot {
	generation u16
	state      ResourceState
	desc       SamplerDesc
}

// make_sampler creates a sampler resource.
pub fn (c &Context) make_sampler(desc SamplerDesc) !Sampler {
	if !c.valid {
		return error('gfx: make_sampler called on an invalid context'@error)
	}
	for i := 0; i < c.samplers.len; i++ {
		if c.samplers[i].state == .free {
			c.samplers[i].desc = desc
			c.samplers[i].state = .alive
			if c.samplers[i].generation == u16(0) {
				c.samplers[i].generation = u16(1)
			}
			return Sampler{
				id: (u32(c.samplers[i].generation) << u32(16)) | u32(i + 1)
			}
		}
	}
	return error('gfx: sampler pool exhausted (${c.samplers.len} slots, tweak with `-d gfx_max_samplers=N`)'@error)
}

// destroy_sampler releases `sampler` and its slot for reuse. Stale handles are ignored.
pub fn (c &Context) destroy_sampler(sampler Sampler) {
	slot := c.sampler_slot(sampler) or { return }
	slot.state = .free
	slot.generation++
	if slot.generation == u16(0) {
		slot.generation = u16(1)
	}
}

fn (c &Context) sampler_slot(sampler Sampler) !&SamplerSlot {
	slot_index :: int(sampler.id & u32(0xffff)) - 1
	generation :: u16(sampler.id >> u32(16))
	if slot_index < 0 || slot_index >= c.samplers.len {
		return error('gfx: invalid sampler handle'@error)
	}
	if c.samplers[slot_index].state != .alive || c.samplers[slot_index].generation != generation {
		return error('gfx: stale sampler handle'@error)
	}
	return &c.samplers[slot_index]
}

// Bindings configures `apply_bindings`.
@[params]
pub struct Bindings {
	vertex_buffer Buffer
	index_buffer  Buffer // optional, `draw` reads u16 indices if given
	image         Image // optional texture, sampled if the pipeline layout has an uv attribute
	sampler       Sampler // optional, a zero handle samples nearest with repeat
}

// make_buffer creates a buffer resource, copying `desc.size` bytes of `desc.data` if given.
pub fn (c &Context) make_buffer(desc BufferDesc) !Buffer {
	if !c.valid {
		return error('gfx: make_buffer called on an invalid context'@error)
	}
	if desc.size <= 0 {
		return error('gfx: make_buffer needs a positive size, got ${desc.size}'@error)
	}
	for i := 0; i < c.buffers.len; i++ {
		if c.buffers[i].state == .free {
			c.buffers[i].desc = desc
			c.buffers[i].state = .alive
			if c.buffers[i].generation == u16(0) {
				c.buffers[i].generation = u16(1)
			}
			c.backend_make_buffer(&c.buffers[i]) or {
				c.buffers[i].state = .free
				return err
			}
			return Buffer{
				id: (u32(c.buffers[i].generation) << u32(16)) | u32(i + 1)
			}
		}
	}
	return error('gfx: buffer pool exhausted (${c.buffers.len} slots, tweak with `-d gfx_max_buffers=N`)'@error)
}

// update_buffer overwrites the first `size` bytes of `buffer` with `data`.
pub fn (c &Context) update_buffer(buffer Buffer, data &void, size int) ! {
	slot := c.buffer_slot(buffer)!
	if size < 0 || size > slot.desc.size {
		return error('gfx: update_buffer of ${size} bytes does not fit the ${slot.desc.size} byte buffer'@error)
	}
	if data == nil {
		return error('gfx: update_buffer called with nil data'@error)
	}
	c.backend_update_buffer(slot, data, size)
}

// destroy_buffer releases `buffer` and its slot for reuse. Stale handles are ignored.
pub fn (c &Context) destroy_buffer(buffer Buffer) {
	slot := c.buffer_slot(buffer) or { return }
	c.backend_discard_buffer(slot)
	slot.state = .free
	slot.generation++
	if slot.generation == u16(0) {
		slot.generation = u16(1)
	}
}

fn (c &Context) buffer_slot(buffer Buffer) !&BufferSlot {
	slot_index :: int(buffer.id & u32(0xffff)) - 1
	generation :: u16(buffer.id >> u32(16))
	if slot_index < 0 || slot_index >= c.buffers.len {
		return error('gfx: invalid buffer handle'@error)
	}
	if c.buffers[slot_index].state != .alive || c.buffers[slot_index].generation != generation {
		return error('gfx: stale buffer handle'@error)
	}
	return &c.buffers[slot_index]
}

// make_shader creates a shader resource.
pub fn (c &Context) make_shader(desc ShaderDesc) !Shader {
	if !c.valid {
		return error('gfx: make_shader called on an invalid context'@error)
	}
	for i := 0; i < c.shaders.len; i++ {
		if c.shaders[i].state == .free {
			c.shaders[i].desc = desc
			c.shaders[i].state = .alive
			if c.shaders[i].generation == u16(0) {
				c.shaders[i].generation = u16(1)
			}
			c.backend_make_shader(&c.shaders[i]) or {
				c.shaders[i].state = .free
				return err
			}
			return Shader{
				id: (u32(c.shaders[i].generation) << u32(16)) | u32(i + 1)
			}
		}
	}
	return error('gfx: shader pool exhausted (${c.shaders.len} slots, tweak with `-d gfx_max_shaders=N`)'@error)
}

// destroy_shader releases `shader` and its slot for reuse. Stale handles are ignored.
pub fn (c &Context) destroy_shader(shader Shader) {
	slot := c.shader_slot(shader) or { return }
	c.backend_discard_shader(slot)
	slot.state = .free
	slot.generation++
	if slot.generation == u16(0) {
		slot.generation = u16(1)
	}
}

fn (c &Context) shader_slot(shader Shader) !&ShaderSlot {
	slot_index :: int(shader.id & u32(0xffff)) - 1
	generation :: u16(shader.id >> u32(16))
	if slot_index < 0 || slot_index >= c.shaders.len {
		return error('gfx: invalid shader handle'@error)
	}
	if c.shaders[slot_index].state != .alive || c.shaders[slot_index].generation != generation {
		return error('gfx: stale shader handle'@error)
	}
	return &c.shaders[slot_index]
}

// make_pipeline creates a pipeline resource from `desc`.
pub fn (c &Context) make_pipeline(desc PipelineDesc) !Pipeline {
	if !c.valid {
		return error('gfx: make_pipeline called on an invalid context'@error)
	}
	fragment_slot :: c.shader_slot(desc.shader)!
	if fragment_slot.program.valid && fragment_slot.program.kind == .compute {
		return error('gfx: make_pipeline needs a `fragment` shader, not a `compute` one (use `dispatch`)'@error)
	}
	if desc.layout.len == 0 || desc.layout.len > c_max_pipeline_attributes {
		return error('gfx: a pipeline layout needs 1 to ${c_max_pipeline_attributes} vertex attributes, got ${desc.layout.len}'@error)
	}
	stride := 0
	position_offset := -1
	position_format := VertexFormat.float2
	color_offset := -1
	color_format := VertexFormat.float4
	uv_offset := -1
	for attr_index := 0; attr_index < desc.layout.len; attr_index++ {
		attr :: desc.layout[attr_index]
		if attr.semantic == .position {
			if position_offset >= 0 {
				return error('gfx: a pipeline layout takes one position attribute'@error)
			}
			if attr.format == .ubyte4n || attr.format == .float1 {
				return error('gfx: a position attribute must be float2, float3 or float4'@error)
			}
			position_offset = stride
			position_format = attr.format
		}
		if attr.semantic == .color {
			if color_offset >= 0 {
				return error('gfx: a pipeline layout takes one color attribute'@error)
			}
			if attr.format != .float4 && attr.format != .ubyte4n {
				return error('gfx: a color attribute must be float4 or ubyte4n'@error)
			}
			color_offset = stride
			color_format = attr.format
		}
		if attr.semantic == .uv {
			if uv_offset >= 0 {
				return error('gfx: a pipeline layout takes one uv attribute'@error)
			}
			if attr.format != .float2 {
				return error('gfx: an uv attribute must be float2'@error)
			}
			uv_offset = stride
		}
		stride += vertex_format_size(attr.format)
	}
	if position_offset < 0 {
		return error('gfx: a pipeline layout needs a position attribute (`gfx.pos2()`/`pos3()`/`pos4()`)'@error)
	}
	for i := 0; i < c.pipelines.len; i++ {
		if c.pipelines[i].state == .free {
			c.pipelines[i].shader = desc.shader
			c.pipelines[i].stride = stride
			c.pipelines[i].position_format = position_format
			c.pipelines[i].position_offset = position_offset
			c.pipelines[i].color_format = color_format
			c.pipelines[i].color_offset = color_offset
			c.pipelines[i].uv_offset = uv_offset
			c.pipelines[i].primitive = desc.primitive
			c.pipelines[i].depth_write = desc.depth_write
			c.pipelines[i].depth_compare = desc.depth_compare
			c.pipelines[i].state = .alive
			if c.pipelines[i].generation == u16(0) {
				c.pipelines[i].generation = u16(1)
			}
			return Pipeline{
				id: (u32(c.pipelines[i].generation) << u32(16)) | u32(i + 1)
			}
		}
	}
	return error('gfx: pipeline pool exhausted (${c.pipelines.len} slots, tweak with `-d gfx_max_pipelines=N`)'@error)
}

// destroy_pipeline releases `pipeline` and its slot for reuse. Stale handles are ignored.
pub fn (c &Context) destroy_pipeline(pipeline Pipeline) {
	slot := c.pipeline_slot(pipeline) or { return }
	c.backend_discard_pipeline(slot)
	slot.state = .free
	slot.generation++
	if slot.generation == u16(0) {
		slot.generation = u16(1)
	}
}

fn (c &Context) pipeline_slot(pipeline Pipeline) !&PipelineSlot {
	slot_index :: int(pipeline.id & u32(0xffff)) - 1
	generation :: u16(pipeline.id >> u32(16))
	if slot_index < 0 || slot_index >= c.pipelines.len {
		return error('gfx: invalid pipeline handle'@error)
	}
	if c.pipelines[slot_index].state != .alive || c.pipelines[slot_index].generation != generation {
		return error('gfx: stale pipeline handle'@error)
	}
	return &c.pipelines[slot_index]
}

// apply_pipeline makes `pipeline` the pipeline the next `draw` uses.
pub fn (c &Context) apply_pipeline(pipeline Pipeline) {
	assert c.in_pass, '`apply_pipeline` called outside of a pass'
	c.applied_pipeline = pipeline
}

// apply_bindings makes `bindings` the resource bindings the next `draw` uses.
pub fn (c &Context) apply_bindings(bindings Bindings) {
	assert c.in_pass, '`apply_bindings` called outside of a pass'
	c.applied_vertex_buffer = bindings.vertex_buffer
	c.applied_index_buffer = bindings.index_buffer
	c.applied_image = bindings.image
	c.applied_sampler = bindings.sampler
}

// apply_uniforms makes `uniforms` the uniform data the next `draw` uses.
pub fn (c &Context) apply_uniforms(uniforms Uniforms) {
	assert c.in_pass, '`apply_uniforms` called outside of a pass'
	c.uniforms = uniforms
}

// draw renders `count` u16 indices, or vertices without an index buffer, from `base` with the applied
// pipeline, bindings and uniforms.
pub fn (c &Context) draw(base int, count int) {
	assert c.in_pass, '`draw` called outside of a pass'
	if count <= 0 || base < 0 {
		return
	}
	c.backend_draw(base, count)
}

// dispatch runs compute shader `shader` over all pixels of image `img`, storing each invocation's `out_color`.
// NOTE: should run *outside* of passes
// NOTE: `img` must *not* be multisampled
pub fn (c &Context) dispatch(shader Shader, img Image) ! {
	if !c.valid {
		return error('gfx: dispatch called on an invalid context'@error)
	}
	if c.in_pass {
		return error('gfx: dispatch called inside a pass (call it outside `begin_pass`/`end_pass`)'@error)
	}
	compute_slot := c.shader_slot(shader)!
	if !compute_slot.program.valid {
		return error('gfx: dispatch needs a shader compiled from `compute { ... }` source'@error)
	}
	if compute_slot.program.kind != .compute {
		return error('gfx: dispatch needs a `compute` shader, not a `fragment` one'@error)
	}
	target_slot := c.image_slot(img)!

	if target_slot.desc.sample_count > 1 {
		return error('gfx: dispatch needs an image with `sample_count: 1`, got ${target_slot.desc.sample_count}'@error)
	}
	c.backend_dispatch(&compute_slot.program, target_slot)!
}
