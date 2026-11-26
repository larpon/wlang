// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

// __spirv_debug_compile compiles WSL `src` and returns its SPIR-V words, or an empty array on a compile error.
pub fn __spirv_debug_compile(src string, a mem.Allocator) []u32 {
	alloc :: __pick_allocator(a, context.@allocator)
	prog :: compile_shader(src, alloc)
	if !prog.valid {
		return []u32{@allocator: alloc}
	}
	if prog.kind == .compute {
		return shader_to_spirv_compute(&prog, alloc)
	}
	return shader_to_spirv_fragment(&prog, alloc)
}

// Fixed SPIR-V result ids, `alloc_id` continues at `c_spv_id_first_free`.
c_spv_id_glsl_std_450 :: 1
c_spv_id_void :: 2
c_spv_id_void_fn :: 3
c_spv_id_float :: 4
c_spv_id_vec4 :: 5
c_spv_id_mat4 :: 6
c_spv_id_push_constant_struct :: 7
c_spv_id_push_constant_struct_ptr :: 8
c_spv_id_push_constants :: 9
c_spv_id_input_vec4_ptr :: 10
c_spv_id_v_color :: 11
c_spv_id_output_vec4_ptr :: 12
c_spv_id_out_color :: 13
c_spv_id_int :: 14
c_spv_id_int_one :: 15
c_spv_id_push_constant_vec4_ptr :: 16
c_spv_id_main :: 17
c_spv_id_main_label :: 18
c_spv_id_float_zero :: 19
c_spv_id_frag_coord :: 20
c_spv_id_first_free :: 21

c_spv_op_ext_inst_import :: 11
c_spv_op_ext_inst :: 12
c_spv_op_memory_model :: 14
c_spv_op_entry_point :: 15
c_spv_op_execution_mode :: 16
c_spv_op_capability :: 17
c_spv_op_type_void :: 19
c_spv_op_type_int :: 21
c_spv_op_type_float :: 22
c_spv_op_type_vector :: 23
c_spv_op_type_matrix :: 24
c_spv_op_type_image :: 25
c_spv_op_type_struct :: 30
c_spv_op_type_pointer :: 32
c_spv_op_type_function :: 33
c_spv_op_constant :: 43
c_spv_op_constant_composite :: 44
c_spv_op_function :: 54
c_spv_op_function_end :: 56
c_spv_op_variable :: 59
c_spv_op_load :: 61
c_spv_op_store :: 62
c_spv_op_access_chain :: 65
c_spv_op_decorate :: 71
c_spv_op_member_decorate :: 72
c_spv_op_composite_construct :: 80
c_spv_op_composite_extract :: 81
c_spv_op_image_write :: 99
c_spv_op_image_query_size :: 104
c_spv_op_convert_u_to_f :: 112
c_spv_op_f_negate :: 127
c_spv_op_f_add :: 129
c_spv_op_f_sub :: 131
c_spv_op_f_mul :: 133
c_spv_op_f_div :: 136
c_spv_op_dot :: 148
c_spv_op_label :: 248
c_spv_op_return :: 253

c_spv_storage_uniform_constant :: 0
c_spv_storage_input :: 1
c_spv_storage_output :: 3
c_spv_storage_push_constant :: 9

c_spv_decoration_block :: 2
c_spv_decoration_col_major :: 5
c_spv_decoration_matrix_stride :: 7
c_spv_decoration_builtin :: 11
c_spv_decoration_location :: 30
c_spv_decoration_binding :: 33
c_spv_decoration_descriptor_set :: 34
c_spv_decoration_offset :: 35

// SpvModule collects the SPIR-V module sections in their required order.
struct SpvModule {
	preamble          []u32
	decorations       []u32
	types_and_globals []u32
	main_body         []u32
	next_id           int
	float_const_bits  []u32
	float_const_ids   []int
}

fn make_spv_module(allocator mem.Allocator) SpvModule {
	return SpvModule{
		preamble:          []u32{@allocator: allocator}
		decorations:       []u32{@allocator: allocator}
		types_and_globals: []u32{@allocator: allocator}
		main_body:         []u32{@allocator: allocator}
		next_id:           c_spv_id_first_free
		float_const_bits:  []u32{@allocator: allocator}
		float_const_ids:   []int{@allocator: allocator}
	}
}

fn spv_f32_bits(value f32) u32 {
	bits_source := value
	bits :: &u32(&bits_source)
	return bits[0]
}

// spv_instr_header returns the first word of an instruction, its total word count in the high 16 bits.
fn spv_instr_header(opcode int, word_count int) u32 {
	return (u32(word_count) << u32(16)) | u32(opcode)
}

fn (g &SpvModule) alloc_id() int {
	id :: g.next_id
	g.next_id++
	return id
}

fn spv_emit(section &[]u32, opcode int, operands []int) {
	section << spv_instr_header(opcode, operands.len + 1)
	for operand in operands {
		section << u32(operand)
	}
}

// float_const_id returns the id of an OpConstant %float with IEEE-754 `bits`, creating and caching it.
fn (g &SpvModule) float_const_id(bits u32) int {
	for i := 0; i < g.float_const_bits.len; i++ {
		if g.float_const_bits[i] == bits {
			return g.float_const_ids[i]
		}
	}
	const_id :: g.alloc_id()
	spv_emit(&g.types_and_globals, c_spv_op_constant, [c_spv_id_float, const_id, int(bits)])
	g.float_const_bits << bits
	g.float_const_ids << const_id
	return const_id
}

fn (g &SpvModule) emit_glsl_import_and_memory_model() {
	g.preamble << spv_instr_header(c_spv_op_ext_inst_import, 2 + 4)
	g.preamble << u32(c_spv_id_glsl_std_450)
	spv_push_string(&g.preamble, 'GLSL.std.450')
	spv_emit(&g.preamble, c_spv_op_memory_model, [0, 1])
}

fn (g &SpvModule) emit_base_types() {
	spv_emit(&g.types_and_globals, c_spv_op_type_void, [c_spv_id_void])
	spv_emit(&g.types_and_globals, c_spv_op_type_function, [c_spv_id_void_fn, c_spv_id_void])
	spv_emit(&g.types_and_globals, c_spv_op_type_float, [c_spv_id_float, 32])
	spv_emit(&g.types_and_globals, c_spv_op_type_vector, [c_spv_id_vec4, c_spv_id_float, 4])
}

fn (g &SpvModule) emit_float_zero() {
	spv_emit(&g.types_and_globals, c_spv_op_constant, [
		c_spv_id_float,
		c_spv_id_float_zero,
		int(spv_f32_bits(f32(0.0))),
	])
}

fn (g &SpvModule) emit_const_composites(prog &ShaderProgram, allocator mem.Allocator) []int {
	const_ids := []int{len: prog.consts.len, @allocator: allocator}
	for i := 0; i < prog.consts.len; i++ {
		value :: prog.consts[i]
		x_id :: g.float_const_id(spv_f32_bits(value.x))
		y_id :: g.float_const_id(spv_f32_bits(value.y))
		z_id :: g.float_const_id(spv_f32_bits(value.z))
		w_id :: g.float_const_id(spv_f32_bits(value.w))
		composite_id :: g.alloc_id()
		spv_emit(&g.types_and_globals, c_spv_op_constant_composite, [
			c_spv_id_vec4,
			composite_id,
			x_id,
			y_id,
			z_id,
			w_id,
		])
		const_ids[i] = composite_id
	}
	return const_ids
}

fn (g &SpvModule) emit_main_start() {
	spv_emit(&g.main_body, c_spv_op_function, [c_spv_id_void, c_spv_id_main, 0, c_spv_id_void_fn])
	spv_emit(&g.main_body, c_spv_op_label, [c_spv_id_main_label])
}

fn (g &SpvModule) emit_main_end() {
	spv_emit(&g.main_body, c_spv_op_return, []int{})
	spv_emit(&g.main_body, c_spv_op_function_end, []int{})
}

// emit_program emits the instructions of `prog` and returns the value id of each register.
// An `input*_id` or `tint_id` of `-1` marks a value the stage does not provide.
fn (g &SpvModule) emit_program(prog &ShaderProgram, const_ids []int, input0_id int, input1_id int, input2_id int, tint_id int, allocator mem.Allocator) []int {
	reg_ids := []int{len: prog.reg_count, @allocator: allocator}
	for i := 0; i < prog.reg_count; i++ {
		reg_ids[i] = c_spv_id_float_zero
	}
	for i := 0; i < prog.instructions.len; i++ {
		instr :: prog.instructions[i]
		reg_ids[instr.dst] = g.emit_instr(instr, reg_ids, const_ids, input0_id, input1_id, input2_id, tint_id)
	}
	return reg_ids
}

// finish returns the module words and frees the sections.
fn (g &SpvModule) finish(allocator mem.Allocator) []u32 {
	words := []u32{@allocator: allocator}
	words << u32(0x07230203) // magic
	words << u32(0x00010000) // version 1.0
	words << u32(0) // generator
	words << u32(g.next_id) // id bound
	words << u32(0) // schema
	for word in g.preamble {
		words << word
	}
	for word in g.decorations {
		words << word
	}
	for word in g.types_and_globals {
		words << word
	}
	for word in g.main_body {
		words << word
	}
	g.preamble.free()
	g.decorations.free()
	g.types_and_globals.free()
	g.main_body.free()
	g.float_const_bits.free()
	g.float_const_ids.free()
	return words
}

// shader_to_spirv_fragment returns the SPIR-V words of a fragment module for `prog`, or an empty array for a
// non-fragment program. Input `v_color` and the output are at location 0, the tint is push constant member 1.
fn shader_to_spirv_fragment(prog &ShaderProgram, allocator mem.Allocator) []u32 {
	if prog.kind != .fragment {
		return []u32{@allocator: allocator}
	}
	spv_module := make_spv_module(allocator)

	spv_emit(&spv_module.preamble, c_spv_op_capability, [1]) // Shader
	spv_module.emit_glsl_import_and_memory_model()
	spv_module.preamble << spv_instr_header(c_spv_op_entry_point, 3 + 2 + 3)
	spv_module.preamble << u32(4) // Fragment
	spv_module.preamble << u32(c_spv_id_main)
	spv_push_string(&spv_module.preamble, 'main')
	spv_module.preamble << u32(c_spv_id_v_color)
	spv_module.preamble << u32(c_spv_id_out_color)
	spv_module.preamble << u32(c_spv_id_frag_coord)
	spv_emit(&spv_module.preamble, c_spv_op_execution_mode, [c_spv_id_main, 7]) // OriginUpperLeft

	spv_emit(&spv_module.decorations, c_spv_op_decorate, [c_spv_id_v_color, c_spv_decoration_location, 0])
	spv_emit(&spv_module.decorations, c_spv_op_decorate, [c_spv_id_out_color, c_spv_decoration_location, 0])
	spv_emit(&spv_module.decorations, c_spv_op_decorate, [c_spv_id_frag_coord, c_spv_decoration_builtin, 15]) // FragCoord
	spv_emit(&spv_module.decorations, c_spv_op_decorate, [c_spv_id_push_constant_struct, c_spv_decoration_block])
	// member 0 is the column major mvp, member 1 the tint
	spv_emit(&spv_module.decorations, c_spv_op_member_decorate, [
		c_spv_id_push_constant_struct,
		0,
		c_spv_decoration_offset,
		0,
	])
	spv_emit(&spv_module.decorations, c_spv_op_member_decorate, [c_spv_id_push_constant_struct, 0, c_spv_decoration_col_major])
	spv_emit(&spv_module.decorations, c_spv_op_member_decorate, [
		c_spv_id_push_constant_struct, 0,
		c_spv_decoration_matrix_stride, 16,
	])
	spv_emit(&spv_module.decorations, c_spv_op_member_decorate, [
		c_spv_id_push_constant_struct,
		1,
		c_spv_decoration_offset,
		64,
	])

	spv_module.emit_base_types()
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_matrix, [c_spv_id_mat4, c_spv_id_vec4, 4])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_struct, [
		c_spv_id_push_constant_struct,
		c_spv_id_mat4,
		c_spv_id_vec4,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_pointer, [
		c_spv_id_push_constant_struct_ptr,
		c_spv_storage_push_constant,
		c_spv_id_push_constant_struct,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_variable, [
		c_spv_id_push_constant_struct_ptr,
		c_spv_id_push_constants,
		c_spv_storage_push_constant,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_pointer, [
		c_spv_id_input_vec4_ptr,
		c_spv_storage_input,
		c_spv_id_vec4,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_variable, [
		c_spv_id_input_vec4_ptr,
		c_spv_id_v_color,
		c_spv_storage_input,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_variable, [
		c_spv_id_input_vec4_ptr,
		c_spv_id_frag_coord,
		c_spv_storage_input,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_pointer, [
		c_spv_id_output_vec4_ptr,
		c_spv_storage_output,
		c_spv_id_vec4,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_variable, [
		c_spv_id_output_vec4_ptr,
		c_spv_id_out_color,
		c_spv_storage_output,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_int, [c_spv_id_int, 32, 1])
	spv_emit(&spv_module.types_and_globals, c_spv_op_constant, [c_spv_id_int, c_spv_id_int_one, 1])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_pointer, [
		c_spv_id_push_constant_vec4_ptr,
		c_spv_storage_push_constant,
		c_spv_id_vec4,
	])
	spv_module.emit_float_zero()
	const_ids := spv_module.emit_const_composites(prog, allocator)

	spv_module.emit_main_start()
	v_color_id :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_load, [c_spv_id_vec4, v_color_id, c_spv_id_v_color])
	tint_ptr_id :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_access_chain, [
		c_spv_id_push_constant_vec4_ptr, tint_ptr_id,
		c_spv_id_push_constants, c_spv_id_int_one,
	])
	tint_id :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_load, [c_spv_id_vec4, tint_id, tint_ptr_id])
	// `frag_coord` is the pixel index, FragCoord is at the pixel center
	frag_coord_center_id :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_load, [c_spv_id_vec4, frag_coord_center_id, c_spv_id_frag_coord])
	frag_coord_floor_id :: spv_module.emit_ext_inst(8, [frag_coord_center_id]) // Floor
	frag_coord_id :: spv_module.emit_construct4(spv_module.extract_lane(frag_coord_floor_id, 0), spv_module.extract_lane(frag_coord_floor_id, 1), c_spv_id_float_zero, c_spv_id_float_zero)

	// the built-in Vulkan vertex stage has no `v_uv`
	reg_ids := spv_module.emit_program(prog, const_ids, v_color_id, -1, frag_coord_id, tint_id, allocator)
	spv_emit(&spv_module.main_body, c_spv_op_store, [c_spv_id_out_color, reg_ids[prog.output_reg]])
	spv_module.emit_main_end()
	const_ids.free()
	reg_ids.free()
	return spv_module.finish(allocator)
}

// shader_to_spirv_compute returns the SPIR-V words of a compute module for `prog`, or an empty array for a
// non-compute program. The module writes `out_color` to pixel `gid` of the rgba8 storage image at binding 0.
fn shader_to_spirv_compute(prog &ShaderProgram, allocator mem.Allocator) []u32 {
	if prog.kind != .compute {
		return []u32{@allocator: allocator}
	}
	spv_module := make_spv_module(allocator)
	uint_type_id :: spv_module.alloc_id()
	uvec3_type_id :: spv_module.alloc_id()
	uvec2_type_id :: spv_module.alloc_id()
	input_uvec3_ptr_id :: spv_module.alloc_id()
	global_invocation_id :: spv_module.alloc_id()
	image_type_id :: spv_module.alloc_id()
	image_ptr_id :: spv_module.alloc_id()
	image_var_id :: spv_module.alloc_id()

	spv_emit(&spv_module.preamble, c_spv_op_capability, [1]) // Shader
	spv_emit(&spv_module.preamble, c_spv_op_capability, [50]) // ImageQuery
	spv_module.emit_glsl_import_and_memory_model()
	spv_module.preamble << spv_instr_header(c_spv_op_entry_point, 3 + 2 + 1)
	spv_module.preamble << u32(5) // GLCompute
	spv_module.preamble << u32(c_spv_id_main)
	spv_push_string(&spv_module.preamble, 'main')
	spv_module.preamble << u32(global_invocation_id)
	spv_emit(&spv_module.preamble, c_spv_op_execution_mode, [c_spv_id_main, 17, 1, 1, 1]) // LocalSize 1 1 1

	spv_emit(&spv_module.decorations, c_spv_op_decorate, [global_invocation_id, c_spv_decoration_builtin, 28]) // GlobalInvocationId
	spv_emit(&spv_module.decorations, c_spv_op_decorate, [image_var_id, c_spv_decoration_descriptor_set, 0])
	spv_emit(&spv_module.decorations, c_spv_op_decorate, [image_var_id, c_spv_decoration_binding, 0])

	spv_module.emit_base_types()
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_int, [uint_type_id, 32, 0])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_vector, [uvec3_type_id, uint_type_id, 3])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_vector, [uvec2_type_id, uint_type_id, 2])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_pointer, [input_uvec3_ptr_id, c_spv_storage_input, uvec3_type_id])
	spv_emit(&spv_module.types_and_globals, c_spv_op_variable, [input_uvec3_ptr_id, global_invocation_id, c_spv_storage_input])
	// 2D, no depth, not arrayed, single sampled, sampled 2 = storage image, format 4 = Rgba8
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_image, [image_type_id, c_spv_id_float, 1, 0, 0, 0, 2, 4])
	spv_emit(&spv_module.types_and_globals, c_spv_op_type_pointer, [
		image_ptr_id,
		c_spv_storage_uniform_constant,
		image_type_id,
	])
	spv_emit(&spv_module.types_and_globals, c_spv_op_variable, [image_ptr_id, image_var_id, c_spv_storage_uniform_constant])
	spv_module.emit_float_zero()
	const_ids := spv_module.emit_const_composites(prog, allocator)

	spv_module.emit_main_start()
	gid_uvec3 :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_load, [uvec3_type_id, gid_uvec3, global_invocation_id])
	gid_x :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_composite_extract, [uint_type_id, gid_x, gid_uvec3, 0])
	gid_y :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_composite_extract, [uint_type_id, gid_y, gid_uvec3, 1])
	gid_x_float :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_convert_u_to_f, [c_spv_id_float, gid_x_float, gid_x])
	gid_y_float :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_convert_u_to_f, [c_spv_id_float, gid_y_float, gid_y])
	gid_vec4 :: spv_module.emit_construct4(gid_x_float, gid_y_float, c_spv_id_float_zero, c_spv_id_float_zero)
	image :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_load, [image_type_id, image, image_var_id])
	size_uvec2 :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_image_query_size, [uvec2_type_id, size_uvec2, image])
	size_x :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_composite_extract, [uint_type_id, size_x, size_uvec2, 0])
	size_y :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_composite_extract, [uint_type_id, size_y, size_uvec2, 1])
	size_x_float :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_convert_u_to_f, [c_spv_id_float, size_x_float, size_x])
	size_y_float :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_convert_u_to_f, [c_spv_id_float, size_y_float, size_y])
	size_vec4 :: spv_module.emit_construct4(size_x_float, size_y_float, c_spv_id_float_zero, c_spv_id_float_zero)
	reg_ids := spv_module.emit_program(prog, const_ids, gid_vec4, size_vec4, -1, -1, allocator)
	pixel_coord :: spv_module.alloc_id()
	spv_emit(&spv_module.main_body, c_spv_op_composite_construct, [uvec2_type_id, pixel_coord, gid_x, gid_y])
	spv_emit(&spv_module.main_body, c_spv_op_image_write, [image, pixel_coord, reg_ids[prog.output_reg]])
	spv_module.emit_main_end()
	const_ids.free()
	reg_ids.free()
	return spv_module.finish(allocator)
}

fn (g &SpvModule) emit_instr(instr SInstr, reg_ids []int, const_ids []int, input0_id int, input1_id int, input2_id int, tint_id int) int {
	if instr.op == .load_input {
		if instr.imm == 0 && input0_id >= 0 {
			return input0_id
		}
		if instr.imm == 1 && input1_id >= 0 {
			return input1_id
		}
		if instr.imm == 2 && input2_id >= 0 {
			return input2_id
		}
		return g.emit_zero_vec4()
	}
	if instr.op == .load_uniform {
		if tint_id >= 0 {
			return tint_id
		}
		return g.emit_zero_vec4()
	}
	if instr.op == .load_const {
		return const_ids[instr.imm]
	}
	if instr.op == .sample {
		return g.emit_zero_vec4() // the Vulkan built-in pipeline has no texture for sampling
	}
	if instr.op == .move {
		return reg_ids[instr.a]
	}
	if instr.op == .neg {
		result_id :: g.alloc_id()
		spv_emit(&g.main_body, c_spv_op_f_negate, [c_spv_id_vec4, result_id, reg_ids[instr.a]])
		return result_id
	}
	if instr.op == .add {
		return g.emit_binop(c_spv_op_f_add, reg_ids[instr.a], reg_ids[instr.b])
	}
	if instr.op == .sub {
		return g.emit_binop(c_spv_op_f_sub, reg_ids[instr.a], reg_ids[instr.b])
	}
	if instr.op == .mul {
		return g.emit_binop(c_spv_op_f_mul, reg_ids[instr.a], reg_ids[instr.b])
	}
	if instr.op == .div {
		return g.emit_binop(c_spv_op_f_div, reg_ids[instr.a], reg_ids[instr.b])
	}
	if instr.op == .swizzle {
		return g.emit_swizzle(reg_ids[instr.a], instr.imm)
	}
	if instr.op == .builtin {
		return g.emit_builtin(instr, reg_ids)
	}
	return g.emit_zero_vec4()
}

fn (g &SpvModule) emit_zero_vec4() int {
	return g.emit_construct4(c_spv_id_float_zero, c_spv_id_float_zero, c_spv_id_float_zero, c_spv_id_float_zero)
}

fn (g &SpvModule) emit_binop(opcode int, left_id int, right_id int) int {
	result_id :: g.alloc_id()
	spv_emit(&g.main_body, opcode, [c_spv_id_vec4, result_id, left_id, right_id])
	return result_id
}

// extract_lane returns the float id of lane `lane` of `vec4_id`, or float 0 for `c_shader_zero_lane`.
fn (g &SpvModule) extract_lane(vec4_id int, lane int) int {
	if lane == c_shader_zero_lane {
		return c_spv_id_float_zero
	}
	result_id :: g.alloc_id()
	spv_emit(&g.main_body, c_spv_op_composite_extract, [c_spv_id_float, result_id, vec4_id, lane])
	return result_id
}

fn (g &SpvModule) emit_construct4(x_id int, y_id int, z_id int, w_id int) int {
	result_id :: g.alloc_id()
	spv_emit(&g.main_body, c_spv_op_composite_construct, [c_spv_id_vec4, result_id, x_id, y_id, z_id, w_id])
	return result_id
}

fn (g &SpvModule) emit_splat(scalar_id int) int {
	return g.emit_construct4(scalar_id, scalar_id, scalar_id, scalar_id)
}

fn (g &SpvModule) emit_swizzle(vec4_id int, pattern int) int {
	if shader_pattern_broadcasts(pattern) {
		return g.emit_splat(g.extract_lane(vec4_id, shader_pattern_lane(pattern, 0)))
	}
	x_id :: g.extract_lane(vec4_id, shader_pattern_lane(pattern, 0))
	y_id :: g.extract_lane(vec4_id, shader_pattern_lane(pattern, 1))
	z_id :: g.extract_lane(vec4_id, shader_pattern_lane(pattern, 2))
	w_id :: g.extract_lane(vec4_id, shader_pattern_lane(pattern, 3))
	return g.emit_construct4(x_id, y_id, z_id, w_id)
}

fn (g &SpvModule) emit_ext_inst(ext_opcode int, args []int) int {
	result_id :: g.alloc_id()
	operands := [c_spv_id_vec4, result_id, c_spv_id_glsl_std_450, ext_opcode]
	for arg in args {
		operands << arg
	}
	spv_emit(&g.main_body, c_spv_op_ext_inst, operands)
	operands.free()
	return result_id
}

fn (g &SpvModule) emit_ext_inst_scalar(ext_opcode int, arg int) int {
	result_id :: g.alloc_id()
	spv_emit(&g.main_body, c_spv_op_ext_inst, [c_spv_id_float, result_id, c_spv_id_glsl_std_450, ext_opcode, arg])
	return result_id
}

fn (g &SpvModule) emit_builtin(instr SInstr, reg_ids []int) int {
	builtin :: SBuiltin(instr.imm)
	a :: reg_ids[instr.a]
	if builtin == .mix {
		return g.emit_ext_inst(46, [a, reg_ids[instr.b], reg_ids[instr.cc]])
	}
	if builtin == .clamp {
		return g.emit_ext_inst(43, [a, reg_ids[instr.b], reg_ids[instr.cc]])
	}
	if builtin == .fmin {
		return g.emit_ext_inst(37, [a, reg_ids[instr.b]])
	}
	if builtin == .fmax {
		return g.emit_ext_inst(40, [a, reg_ids[instr.b]])
	}
	if builtin == .fabs {
		return g.emit_ext_inst(4, [a])
	}
	if builtin == .fsqrt {
		return g.emit_ext_inst(31, [a])
	}
	if builtin == .ffloor {
		return g.emit_ext_inst(8, [a])
	}
	if builtin == .ffract {
		return g.emit_ext_inst(10, [a])
	}
	if builtin == .fsin {
		return g.emit_ext_inst(13, [a])
	}
	if builtin == .fcos {
		return g.emit_ext_inst(14, [a])
	}
	if builtin == .dot {
		dot_id :: g.alloc_id()
		spv_emit(&g.main_body, c_spv_op_dot, [c_spv_id_float, dot_id, a, reg_ids[instr.b]])
		return g.emit_splat(dot_id)
	}
	if builtin == .length {
		return g.emit_splat(g.emit_ext_inst_scalar(66, a))
	}
	if builtin == .vec2 || builtin == .vec3 || builtin == .vec4 {
		arg_count :: shader_builtin_arity(instr.imm)
		x_id :: g.extract_lane(a, 0)
		y_id :: g.extract_lane(reg_ids[instr.b], 0)
		z_id :: if arg_count >= 3 { g.extract_lane(reg_ids[instr.cc], 0) } else { c_spv_id_float_zero }
		w_id :: if arg_count == 4 { g.extract_lane(reg_ids[instr.dd], 0) } else { c_spv_id_float_zero }
		return g.emit_construct4(x_id, y_id, z_id, w_id)
	}
	if builtin == .fscalar {
		return g.emit_splat(g.extract_lane(a, 0))
	}
	return g.emit_zero_vec4()
}

// spv_push_string appends `text` to `section` as SPIR-V literal string, NUL terminated, packed little endian and
// padded to a word boundary.
fn spv_push_string(section &[]u32, text string) {
	word := u32(0)
	shift := 0
	for i := 0; i < text.len; i++ {
		word = word | (u32(text[i]) << u32(shift))
		shift += 8
		if shift == 32 {
			section << word
			word = u32(0)
			shift = 0
		}
	}
	// the final word holds the remaining bytes and the NUL, also if the length is a multiple of 4
	section << word
}
