// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings
$import mem

// GLSLDialect is the GLSL spelling of a GL context, GLSL ES 1.00 for OpenGL ES or GLSL 4.10 for OpenGL 4.1 Core.
struct GLSLDialect {
	version            string // `#version` line, '' for GLSL ES 1.00
	fragment_precision string // default float precision line of fragment shaders
	vertex_input       string // qualifier of vertex attributes
	vertex_output      string // qualifier of vertex shader outputs
	fragment_input     string // qualifier of fragment shader inputs
	fragment_output    string // declaration of the fragment color output, '' for the builtin `gl_FragColor`
	fragment_color     string // fragment color output
	texture_fn         string // 2D texture sampling fn
}

// glsl_es_dialect returns the GLSL ES 1.00 dialect of OpenGL ES contexts.
fn glsl_es_dialect() GLSLDialect {
	return GLSLDialect{
		fragment_precision: 'precision highp float;\n'
		vertex_input:       'attribute'
		vertex_output:      'varying'
		fragment_input:     'varying'
		fragment_color:     'gl_FragColor'
		texture_fn:         'texture2D'
	}
}

// glsl_core_dialect returns the GLSL 4.10 dialect of OpenGL 4.1 Core contexts.
fn glsl_core_dialect() GLSLDialect {
	return GLSLDialect{
		version:         '#version 410 core\n'
		vertex_input:    'in'
		vertex_output:   'out'
		fragment_input:  'in'
		fragment_output: 'out vec4 frag_color;\n'
		fragment_color:  'frag_color'
		texture_fn:      'texture'
	}
}

// shader_to_glsl_fragment returns a fragment shader in `dialect` for `prog`, or '' for a non-fragment program.
// Its varyings and uniforms `v_color`, `v_uv`, `u_tint` and `u_tex` match the built-in gl programs.
fn shader_to_glsl_fragment(prog &ShaderProgram, dialect GLSLDialect, allocator mem.Allocator) string {
	if prog.kind != .fragment {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string(dialect.version)
	builder.write_string(dialect.fragment_precision)
	builder.write_string(dialect.fragment_input)
	builder.write_string(' vec4 v_color;\n')
	builder.write_string(dialect.fragment_input)
	builder.write_string(' vec2 v_uv;\n')
	builder.write_string('uniform vec4 u_tint;\n')
	builder.write_string('uniform sampler2D u_tex;\n')
	builder.write_string(dialect.fragment_output)
	builder.write_string('void main() {\n')
	shader_write_glsl_body(builder, prog, dialect)
	builder.write_byte(`\t`)
	builder.write_string(dialect.fragment_color)
	builder.write_string(' = ')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(';\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

// shader_to_glsl_compute returns a GLSL ES 3.10 compute shader for `prog`, or '' for a non-compute program.
// It stores `out_color` to pixel `gid` of image `img`, at the mirrored row if `u_is_bottom_up` is `1`.
fn shader_to_glsl_compute(prog &ShaderProgram, allocator mem.Allocator) string {
	if prog.kind != .compute {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string('#version 310 es\n')
	builder.write_string('precision highp float;\n')
	builder.write_string('layout(local_size_x = 1, local_size_y = 1) in;\n')
	builder.write_string('layout(rgba8, binding = 0) writeonly uniform highp image2D img;\n')
	builder.write_string('uniform int u_is_bottom_up;\n')
	builder.write_string('void main() {\n')
	builder.write_string('\tivec2 dims = imageSize(img);\n')
	builder.write_string('\tivec2 pixel = ivec2(gl_GlobalInvocationID.xy);\n')
	builder.write_string('\tvec4 gid = vec4(vec2(pixel), 0.0, 0.0);\n')
	builder.write_string('\tvec4 img_size = vec4(vec2(dims), 0.0, 0.0);\n')
	shader_write_glsl_body(builder, prog, glsl_es_dialect())
	builder.write_string('\tif (u_is_bottom_up == 1) {\n')
	builder.write_string('\t\tpixel.y = dims.y - 1 - pixel.y;\n')
	builder.write_string('\t}\n')
	builder.write_string('\timageStore(img, pixel, ')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(');\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

// shader_to_glsl_compute_fragment returns a fragment shader in `dialect` that computes `prog` for the pixel it
// shades, or '' for a non-compute program. It replaces the compute shader on GL contexts without compute shaders,
// `u_dims` is the image size and `gid` counts rows from the top, mirrored if `u_is_bottom_up` is `1`.
fn shader_to_glsl_compute_fragment(prog &ShaderProgram, dialect GLSLDialect, allocator mem.Allocator) string {
	if prog.kind != .compute {
		return ''
	}
	builder := strings.new_builder(1024, allocator)
	builder.write_string(dialect.version)
	builder.write_string(dialect.fragment_precision)
	builder.write_string('uniform vec2 u_dims;\n')
	builder.write_string('uniform int u_is_bottom_up;\n')
	builder.write_string(dialect.fragment_output)
	builder.write_string('void main() {\n')
	builder.write_string('\tvec2 pixel = floor(gl_FragCoord.xy);\n')
	builder.write_string('\tif (u_is_bottom_up == 1) {\n')
	builder.write_string('\t\tpixel.y = u_dims.y - 1.0 - pixel.y;\n')
	builder.write_string('\t}\n')
	builder.write_string('\tvec4 gid = vec4(pixel, 0.0, 0.0);\n')
	builder.write_string('\tvec4 img_size = vec4(u_dims, 0.0, 0.0);\n')
	shader_write_glsl_body(builder, prog, dialect)
	builder.write_byte(`\t`)
	builder.write_string(dialect.fragment_color)
	builder.write_string(' = ')
	shader_write_reg(builder, prog.output_reg)
	builder.write_string(';\n}\n')
	source :: builder.clone(allocator)
	builder.free()
	return source
}

fn shader_write_glsl_body(builder strings.Builder, prog &ShaderProgram, dialect GLSLDialect) {
	for reg := 0; reg < prog.reg_count; reg++ {
		builder.write_string('\tvec4 ')
		shader_write_reg(builder, reg)
		builder.write_string(' = vec4(0.0);\n')
	}
	for i := 0; i < prog.instructions.len; i++ {
		shader_write_glsl_instr(builder, prog, prog.instructions[i], dialect)
	}
}

fn shader_write_glsl_instr(builder strings.Builder, prog &ShaderProgram, instr SInstr, dialect GLSLDialect) {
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
				builder.write_string('vec4(0.0)')
			}
		} else if instr.imm == 0 {
			builder.write_string('v_color')
		} else if instr.imm == 1 {
			builder.write_string('vec4(v_uv, 0.0, 0.0)')
		} else {
			builder.write_string('vec4(floor(gl_FragCoord.xy), 0.0, 0.0)')
		}
	} else if instr.op == .load_uniform {
		builder.write_string('u_tint')
	} else if instr.op == .load_const {
		shader_write_const(builder, 'vec4', prog.consts[instr.imm])
	} else if instr.op == .sample {
		builder.write_string(dialect.texture_fn)
		builder.write_string('(u_tex, ')
		shader_write_reg(builder, instr.a)
		builder.write_string('.xy)')
	} else if instr.op == .swizzle {
		if shader_pattern_broadcasts(instr.imm) {
			// GLSL constructs a vec4 from one scalar by broadcasting it
			builder.write_string('vec4(')
			shader_write_swizzle_lane(builder, instr.a, shader_pattern_lane(instr.imm, 0))
			builder.write_byte(`)`)
		} else {
			shader_write_swizzle_lanes(builder, 'vec4', instr.a, instr.imm)
		}
	} else if instr.op == .builtin {
		shader_write_builtin(builder, 'vec4', instr)
	} else if !shader_write_arith(builder, instr) {
		builder.write_string('vec4(0.0)')
	}
	builder.write_string(';\n')
}
