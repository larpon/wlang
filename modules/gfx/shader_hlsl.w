// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings
$import mem

// shader_to_hlsl_fragment returns the HLSL pixel shader fn `ps_main` for `prog`, or '' for a non-fragment program.
// It reads `i.col`, `i.uv` and `i.pos` of `VSOut`, cbuffer member `tint`, and samples `tex` with `smp`.
fn shader_to_hlsl_fragment(prog &ShaderProgram, allocator mem.Allocator) string {
	if prog.kind != .fragment {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string('float4 ps_main(VSOut i) : SV_TARGET {\n')
	shader_write_hlsl_body(builder, prog)
	builder.write_string('\treturn ')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(';\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

// shader_to_hlsl_compute returns an HLSL compute shader for `prog`, or '' for a non-compute program.
// The shader writes `out_color` to pixel `gid` of RWTexture2D `img` with dimensions `img_size`.
fn shader_to_hlsl_compute(prog &ShaderProgram, allocator mem.Allocator) string {
	if prog.kind != .compute {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string('RWTexture2D<float4> img : register(u0);\n')
	builder.write_string('cbuffer Dims : register(b0) { uint dw; uint dh; };\n')
	builder.write_string('[numthreads(1, 1, 1)]\n')
	builder.write_string('void cs_main(uint3 tid : SV_DispatchThreadID) {\n')
	builder.write_string('\tif (tid.x >= dw || tid.y >= dh) return;\n')
	builder.write_string('\tfloat4 gid = float4(tid.x, tid.y, 0.0, 0.0);\n')
	builder.write_string('\tfloat4 img_size = float4(dw, dh, 0.0, 0.0);\n')
	shader_write_hlsl_body(builder, prog)
	builder.write_string('\timg[int2(tid.x, tid.y)] = ')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(';\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

fn shader_write_hlsl_body(builder strings.Builder, prog &ShaderProgram) {
	for reg := 0; reg < prog.reg_count; reg++ {
		builder.write_string('\tfloat4 ')
		shader_write_reg(builder, reg)
		builder.write_string(' = float4(0.0, 0.0, 0.0, 0.0);\n')
	}
	for i := 0; i < prog.instructions.len; i++ {
		shader_write_hlsl_instr(builder, prog, prog.instructions[i])
	}
}

fn shader_write_hlsl_instr(builder strings.Builder, prog &ShaderProgram, instr SInstr) {
	builder.write_byte(`\t`)
	shader_write_reg(builder, instr.dst)
	builder.write_string(' = ')
	if instr.op == .load_input {
		if prog.kind == .compute {
			if instr.imm == 0 {
				builder.write_string('gid')
			} else if instr.imm == 1 {
				builder.write_string('img_size')
			} else {
				builder.write_string('float4(0.0, 0.0, 0.0, 0.0)')
			}
		} else if instr.imm == 0 {
			builder.write_string('i.col')
		} else if instr.imm == 1 {
			builder.write_string('float4(i.uv, 0.0, 0.0)')
		} else {
			// `frag_coord` is the pixel index, SV_POSITION is at the pixel center
			builder.write_string('float4(floor(i.pos.xy), 0.0, 0.0)')
		}
	} else if instr.op == .load_uniform {
		builder.write_string('tint')
	} else if instr.op == .load_const {
		shader_write_const(builder, 'float4', prog.consts[instr.imm])
	} else if instr.op == .sample {
		builder.write_string('tex.Sample(smp, ')
		shader_write_reg(builder, instr.a)
		builder.write_string('.xy)')
	} else if instr.op == .swizzle {
		if shader_pattern_broadcasts(instr.imm) {
			// HLSL has no one scalar `float4` constructor, the lane is repeated
			lane :: shader_pattern_lane(instr.imm, 0)
			shader_write_swizzle_lanes(builder, 'float4', instr.a, lane | (lane << 3) | (lane << 6) | (lane << 9))
		} else {
			shader_write_swizzle_lanes(builder, 'float4', instr.a, instr.imm)
		}
	} else if instr.op == .builtin {
		shader_write_hlsl_builtin(builder, instr)
	} else if !shader_write_arith(builder, instr) {
		builder.write_string('float4(0.0, 0.0, 0.0, 0.0)')
	}
	builder.write_string(';\n')
}

fn shader_write_hlsl_builtin(builder strings.Builder, instr SInstr) {
	builtin :: SBuiltin(instr.imm)
	if builtin == .mix {
		shader_write_call(builder, 'lerp', instr, 3)
	} else if builtin == .ffract {
		shader_write_call(builder, 'frac', instr, 1)
	} else if shader_component_wise_fn_name(builtin) != '' {
		shader_write_call(builder, shader_component_wise_fn_name(builtin), instr, shader_builtin_arity(instr.imm))
	} else if builtin == .dot {
		shader_write_call(builder, 'dot', instr, 2)
		builder.write_string('.xxxx')
	} else if builtin == .length {
		shader_write_call(builder, 'length', instr, 1)
		builder.write_string('.xxxx')
	} else if builtin == .vec2 || builtin == .vec3 || builtin == .vec4 {
		builder.write_string('float4(')
		shader_write_xs_padded(builder, instr, shader_builtin_arity(instr.imm))
		builder.write_byte(`)`)
	} else if builtin == .fscalar {
		builder.write_byte(`(`)
		shader_write_reg_x(builder, instr.a)
		builder.write_string(').xxxx')
	} else {
		builder.write_string('float4(0.0, 0.0, 0.0, 0.0)')
	}
}
