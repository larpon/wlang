// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings
$import mem

// shader_to_msl_pipeline returns the MSL source of vertex fn `vs_main` and fragment fn `fs_main` of one pipeline.
// `vs_main` reads attribute `pos` (0), `col` (1) if `has_color`, `uv` (2) if `has_uv` and `mvp` from vertex buffer 1.
// `fs_main` reads `tint` from fragment buffer 0 and samples texture 0 with sampler 0 if `is_textured`. Fragment
// program `prog` replaces the builtin `fs_main` if not `nil`, it is always textured.
fn shader_to_msl_pipeline(prog &ShaderProgram, has_color bool, has_uv bool, is_textured bool, allocator mem.Allocator) string {
	builder := strings.new_builder(2048, allocator)
	builder.write_string('#include <metal_stdlib>\n')
	builder.write_string('using namespace metal;\n')
	builder.write_string('struct VertexIn {\n')
	builder.write_string('\tfloat4 pos [[attribute(0)]];\n')
	if has_color {
		builder.write_string('\tfloat4 col [[attribute(1)]];\n')
	}
	if has_uv {
		builder.write_string('\tfloat2 uv [[attribute(2)]];\n')
	}
	builder.write_string('};\n')
	builder.write_string('struct VertexOut {\n')
	builder.write_string('\tfloat4 pos [[position]];\n')
	builder.write_string('\tfloat4 col;\n')
	builder.write_string('\tfloat2 uv;\n')
	builder.write_string('\tfloat point_size [[point_size]];\n')
	builder.write_string('};\n')
	// `[[point_size]]` is a vertex output only, the fragment fns read the other outputs by name
	builder.write_string('struct FragmentIn {\n')
	builder.write_string('\tfloat4 pos [[position]];\n')
	builder.write_string('\tfloat4 col;\n')
	builder.write_string('\tfloat2 uv;\n')
	builder.write_string('};\n')
	builder.write_string('vertex VertexOut vs_main(VertexIn vertex_in [[stage_in]], constant float4x4 &mvp [[buffer(1)]]) {\n')
	builder.write_string('\tVertexOut out;\n')
	builder.write_string('\tout.pos = mvp * vertex_in.pos;\n')
	// a missing color is white, like the GL vertex attribute default of the builtin shader
	builder.write_string(if has_color { '\tout.col = vertex_in.col;\n' } else { '\tout.col = float4(1.0);\n' })
	builder.write_string(if has_uv { '\tout.uv = vertex_in.uv;\n' } else { '\tout.uv = float2(0.0);\n' })
	builder.write_string('\tout.point_size = 1.0;\n')
	builder.write_string('\treturn out;\n')
	builder.write_string('}\n')
	if prog != nil && prog.kind == .fragment {
		builder.write_string('fragment float4 fs_main(FragmentIn input [[stage_in]], constant float4 &tint [[buffer(0)]], texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]]) {\n')
		shader_write_msl_body(builder, prog)
		builder.write_string('\treturn ')
		shader_write_reg(builder, prog.output_reg)
		builder.write_string(';\n')
	} else if is_textured {
		builder.write_string('fragment float4 fs_main(FragmentIn input [[stage_in]], constant float4 &tint [[buffer(0)]], texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]]) {\n')
		builder.write_string('\treturn tex.sample(smp, input.uv) * input.col * tint;\n')
	} else {
		builder.write_string('fragment float4 fs_main(FragmentIn input [[stage_in]], constant float4 &tint [[buffer(0)]]) {\n')
		builder.write_string('\treturn input.col * tint;\n')
	}
	builder.write_string('}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

// shader_to_msl_compute returns an MSL compute kernel `cs_main` for `prog`, or '' for a non-compute program.
// The kernel writes `out_color` to pixel `gid` of texture 0 `img` with dimensions `img_size`.
fn shader_to_msl_compute(prog &ShaderProgram, allocator mem.Allocator) string {
	if prog.kind != .compute {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string('#include <metal_stdlib>\n')
	builder.write_string('using namespace metal;\n')
	builder.write_string('kernel void cs_main(texture2d<float, access::write> img [[texture(0)]], uint2 tid [[thread_position_in_grid]]) {\n')
	builder.write_string('\tuint dw = img.get_width();\n')
	builder.write_string('\tuint dh = img.get_height();\n')
	// the grid is rounded up to whole thread groups
	builder.write_string('\tif (tid.x >= dw || tid.y >= dh) {\n')
	builder.write_string('\t\treturn;\n')
	builder.write_string('\t}\n')
	builder.write_string('\tfloat4 gid = float4(float(tid.x), float(tid.y), 0.0, 0.0);\n')
	builder.write_string('\tfloat4 img_size = float4(float(dw), float(dh), 0.0, 0.0);\n')
	shader_write_msl_body(builder, prog)
	builder.write_string('\timg.write(')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(', tid);\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

fn shader_write_msl_body(builder strings.Builder, prog &ShaderProgram) {
	for reg := 0; reg < prog.reg_count; reg++ {
		builder.write_string('\tfloat4 ')
		shader_write_reg(builder, reg)
		builder.write_string(' = float4(0.0);\n')
	}
	for i := 0; i < prog.instructions.len; i++ {
		shader_write_msl_instr(builder, prog, prog.instructions[i])
	}
}

fn shader_write_msl_instr(builder strings.Builder, prog &ShaderProgram, instr SInstr) {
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
				builder.write_string('float4(0.0)')
			}
		} else if instr.imm == 0 {
			builder.write_string('input.col')
		} else if instr.imm == 1 {
			builder.write_string('float4(input.uv, 0.0, 0.0)')
		} else {
			// `frag_coord` is the pixel index, `[[position]]` is at the pixel center
			builder.write_string('float4(floor(input.pos.xy), 0.0, 0.0)')
		}
	} else if instr.op == .load_uniform {
		builder.write_string('tint')
	} else if instr.op == .load_const {
		shader_write_const(builder, 'float4', prog.consts[instr.imm])
	} else if instr.op == .sample {
		builder.write_string('tex.sample(smp, ')
		shader_write_reg(builder, instr.a)
		builder.write_string('.xy)')
	} else if instr.op == .swizzle {
		if shader_pattern_broadcasts(instr.imm) {
			// MSL constructs a float4 from one scalar by broadcasting it
			builder.write_string('float4(')
			shader_write_swizzle_lane(builder, instr.a, shader_pattern_lane(instr.imm, 0))
			builder.write_byte(`)`)
		} else {
			shader_write_swizzle_lanes(builder, 'float4', instr.a, instr.imm)
		}
	} else if instr.op == .builtin {
		shader_write_builtin(builder, 'float4', instr)
	} else if !shader_write_arith(builder, instr) {
		builder.write_string('float4(0.0)')
	}
	builder.write_string(';\n')
}
