// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings
$import mem

// shader_to_wgsl_fragment returns the WGSL fragment fn `fs_main` for `prog`, or '' for a non-fragment program.
// It reads the interpolated vertex color as `in.col`, the pixel position as `in.pos` and the tint as `u.tint`.
fn shader_to_wgsl_fragment(prog &ShaderProgram, allocator mem.Allocator) string {
	if prog.kind != .fragment {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string('@fragment fn fs_main(in: VSOut) -> @location(0) vec4<f32> {\n')
	shader_write_wgsl_body(builder, prog)
	builder.write_string('\treturn ')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(';\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

// shader_to_wgsl_compute returns a WGSL compute shader module for `prog`, or '' for a non-compute program.
// The module writes `out_color` to pixel `gid` of storage texture `img` with dimensions `img_size`.
fn shader_to_wgsl_compute(prog &ShaderProgram, allocator mem.Allocator) string {
	if prog.kind != .compute {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string('@group(0) @binding(0) var img: texture_storage_2d<rgba8unorm, write>;\n')
	builder.write_string('@compute @workgroup_size(1, 1, 1) fn cs_main(@builtin(global_invocation_id) giv: vec3<u32>) {\n')
	builder.write_string('\tlet dims = textureDimensions(img);\n')
	builder.write_string('\tif (giv.x >= dims.x || giv.y >= dims.y) { return; }\n')
	builder.write_string('\tvar gid: vec4<f32> = vec4<f32>(f32(giv.x), f32(giv.y), 0.0, 0.0);\n')
	builder.write_string('\tvar img_size: vec4<f32> = vec4<f32>(f32(dims.x), f32(dims.y), 0.0, 0.0);\n')
	shader_write_wgsl_body(builder, prog)
	builder.write_string('\ttextureStore(img, vec2<i32>(i32(giv.x), i32(giv.y)), ')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(');\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

fn shader_write_wgsl_body(builder strings.Builder, prog &ShaderProgram) {
	for reg := 0; reg < prog.reg_count; reg++ {
		builder.write_string('\tvar ')
		shader_write_reg(builder, reg)
		builder.write_string(': vec4<f32> = vec4<f32>(0.0);\n')
	}
	for i := 0; i < prog.instructions.len; i++ {
		shader_write_wgsl_instr(builder, prog, prog.instructions[i])
	}
}

fn shader_write_wgsl_instr(builder strings.Builder, prog &ShaderProgram, instr SInstr) {
	builder.write_byte(`\t`)
	shader_write_reg(builder, instr.dst)
	builder.write_string(' = ')
	if instr.op == .load_input {
		if prog.kind == .compute && instr.imm == 0 {
			builder.write_string('gid')
		} else if prog.kind == .compute && instr.imm == 1 {
			builder.write_string('img_size')
		} else if prog.kind == .fragment && instr.imm == 0 {
			builder.write_string('in.col')
		} else if prog.kind == .fragment && instr.imm == 2 {
			// `frag_coord` is the pixel index, `in.pos` is at the pixel center
			builder.write_string('vec4<f32>(floor(in.pos.xy), 0.0, 0.0)')
		} else {
			// the built-in vertex path has no `v_uv`
			builder.write_string('vec4<f32>(0.0)')
		}
	} else if instr.op == .load_uniform {
		builder.write_string('u.tint')
	} else if instr.op == .load_const {
		shader_write_const(builder, 'vec4<f32>', prog.consts[instr.imm])
	} else if instr.op == .sample {
		// the WebGPU built-in pipeline has no texture for sampling
		builder.write_string('vec4<f32>(0.0)')
	} else if instr.op == .swizzle {
		if shader_pattern_broadcasts(instr.imm) {
			builder.write_string('vec4<f32>(')
			shader_write_swizzle_lane(builder, instr.a, shader_pattern_lane(instr.imm, 0))
			builder.write_byte(`)`)
		} else {
			shader_write_swizzle_lanes(builder, 'vec4<f32>', instr.a, instr.imm)
		}
	} else if instr.op == .builtin {
		shader_write_builtin(builder, 'vec4<f32>', instr)
	} else if !shader_write_arith(builder, instr) {
		builder.write_string('vec4<f32>(0.0)')
	}
	builder.write_string(';\n')
}
