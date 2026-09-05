// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings
$import mem

// WSL, the W Shading Language, is a small shader dialect compiled to register bytecode.
// The software backend runs the bytecode per fragment or compute invocation, the other backends translate it to:
// GLSL, HLSL, SPIR-V or WGSL
//
// ```
// fragment {
//   out_color = v_color * tint * texture(v_uv);
// }
// ```
//
// All values are 4-lane vectors (`SVec4`), a scalar broadcasts to all lanes.
// Fragment inputs are `v_color` vec4, `v_uv` vec2 in `.xy`, `frag_coord` vec2 and `tint` vec4.
// Compute inputs are `gid` vec2 and `img_size` vec2. The output is `out_color`.
// Builtins are `texture(uv)`, `mix`, `clamp`, `min`, `max`, `abs`, `sqrt`, `floor`, `fract`, `sin`, `cos`, `dot`,
// `length`, `vec2`/`vec3`/`vec4` and `float`.

c_shader_max_regs :: 32 // shader VM register count

c_shader_max_locals :: 24 // max count of locals in one shader

c_shader_zero_lane :: 7 // swizzle lane code of a lane set to zero

// SVec4 is a 4-lane shader value, a scalar is in all lanes.
struct SVec4 {
	x f32
	y f32
	z f32
	w f32
}

// ShaderKind is the shader stage.
pub enum ShaderKind {
	fragment
	compute
}

// SOp is a bytecode operation kind.
enum SOp {
	load_input // dst = input[imm]
	load_uniform // dst = uniform[imm]
	load_const // dst = consts[imm]
	sample // dst = texture(a), fragment only
	add
	sub
	mul
	div
	neg
	swizzle // dst = a swizzled by imm, see `shader_swizzle_pattern`
	builtin // dst = fn[imm](a, b, cc, dd)
	move
}

// SBuiltin identifies a builtin function.
enum SBuiltin {
	mix
	clamp
	fmin
	fmax
	fabs
	fsqrt
	ffloor
	ffract
	fsin
	fcos
	dot
	length
	vec2
	vec3
	vec4
	fscalar
}

// SInstr is one shader bytecode instruction with up to 4 argument registers.
struct SInstr {
	op  SOp
	dst int
	a   int
	b   int
	cc  int
	dd  int
	imm int
}

// ShaderProgram is compiled WSL bytecode plus its constant table.
struct ShaderProgram {
	kind         ShaderKind
	instructions []SInstr
	consts       []SVec4
	output_reg   int
	reg_count    int
	valid        bool
	err          string
}

fn program_free(program &ShaderProgram) {
	program.instructions.free()
	program.consts.free()
}

// ShaderLocal is a source identifier and its register.
struct ShaderLocal {
	name string
	reg  int
}

// ShaderCompiler is the WSL compiler state for one shader.
struct ShaderCompiler {
	source       string
	pos          int
	kind         ShaderKind
	instructions []SInstr
	consts       []SVec4
	locals       []ShaderLocal
	local_count  int
	next_reg     int
	err          string
	allocator    mem.Allocator
}

fn compile_shader(source string, allocator mem.Allocator) ShaderProgram {
	compiler := ShaderCompiler{
		source:       source
		allocator:    allocator
		instructions: []SInstr{@allocator: allocator}
		consts:       []SVec4{@allocator: allocator}
		locals:       []ShaderLocal{len: c_shader_max_locals, @allocator: allocator}
	}
	compiler.parse()
	if compiler.err != '' {
		compiler.instructions.free()
		compiler.consts.free()
		compiler.locals.free()
		return ShaderProgram{
			valid: false
			err:   compiler.err
		}
	}
	output_reg :: compiler.local_reg('out_color')
	compiler.locals.free()
	if output_reg < 0 {
		compiler.instructions.free()
		compiler.consts.free()
		return ShaderProgram{
			valid: false
			err:   'shader: no `out_color = ...` assignment'
		}
	}
	return ShaderProgram{
		kind:         compiler.kind
		instructions: compiler.instructions
		consts:       compiler.consts
		output_reg:   output_reg
		reg_count:    compiler.next_reg
		valid:        true
	}
}

fn (c &ShaderCompiler) parse() {
	c.skip_ws()
	stage :: c.read_ident()
	if stage == 'fragment' {
		c.kind = .fragment
	} else if stage == 'compute' {
		c.kind = .compute
	} else {
		c.err = 'shader: expected `fragment` or `compute`, got "${stage}"'
		return
	}
	c.skip_ws()
	if !c.eat(`{`) {
		c.err = 'shader: expected `{` after the stage name'
		return
	}
	for {
		c.skip_ws()
		if c.eat(`}`) {
			return
		}
		if c.pos >= int(c.source.len) {
			c.err = 'shader: unterminated shader block (missing `}`)'
			return
		}
		c.parse_statement()
		if c.err != '' {
			return
		}
	}
}

// parse_statement parses `<ident> = <expr> ;`.
fn (c &ShaderCompiler) parse_statement() {
	name :: c.read_ident()
	if name == '' {
		c.err = 'shader: expected an assignment target at "${c.rest_of_source()}"'
		return
	}
	c.skip_ws()
	if !c.eat(`=`) {
		c.err = 'shader: expected `=` after "${name}"'
		return
	}
	value_reg :: c.parse_expr()
	if c.err != '' {
		return
	}
	c.skip_ws()
	if !c.eat(`;`) {
		c.err = 'shader: expected `;` after the assignment to "${name}"'
		return
	}
	local_reg :: c.local_reg_or_alloc(name)
	if c.err != '' {
		return
	}
	c.emit(SInstr{
		op:  .move
		dst: local_reg
		a:   value_reg
	})
}

fn (c &ShaderCompiler) parse_expr() int {
	left := c.parse_term()
	if c.err != '' {
		return -1
	}
	for {
		c.skip_ws()
		operator :: c.peek()
		if operator != `+` && operator != `-` {
			return left
		}
		c.pos++
		right :: c.parse_term()
		if c.err != '' {
			return -1
		}
		dst :: c.alloc_reg()
		c.emit(SInstr{
			op:  if operator == `+` { .add } else { .sub }
			dst: dst
			a:   left
			b:   right
		})
		left = dst
	}
	return left
}

fn (c &ShaderCompiler) parse_term() int {
	left := c.parse_factor()
	if c.err != '' {
		return -1
	}
	for {
		c.skip_ws()
		operator :: c.peek()
		if operator != `*` && operator != `/` {
			return left
		}
		c.pos++
		right :: c.parse_factor()
		if c.err != '' {
			return -1
		}
		dst :: c.alloc_reg()
		c.emit(SInstr{
			op:  if operator == `*` { .mul } else { .div }
			dst: dst
			a:   left
			b:   right
		})
		left = dst
	}
	return left
}

// parse_factor parses a primary with an optional trailing `.swizzle`.
fn (c &ShaderCompiler) parse_factor() int {
	reg := c.parse_primary()
	if c.err != '' {
		return -1
	}
	c.skip_ws()
	if c.peek() == `.` {
		c.pos++
		swizzle :: c.read_ident()
		pattern :: shader_swizzle_pattern(swizzle)
		if pattern < 0 {
			c.err = 'shader: bad swizzle ".${swizzle}"'
			return -1
		}
		dst :: c.alloc_reg()
		c.emit(SInstr{
			op:  .swizzle
			dst: dst
			a:   reg
			imm: pattern
		})
		return dst
	}
	return reg
}

// parse_primary parses a literal, identifier, call, paren group or negation.
fn (c &ShaderCompiler) parse_primary() int {
	c.skip_ws()
	next :: c.peek()
	if next == `(` {
		c.pos++
		reg :: c.parse_expr()
		c.skip_ws()
		if !c.eat(`)`) {
			c.err = 'shader: expected `)`'
			return -1
		}
		return reg
	}
	if next == `-` {
		c.pos++
		reg :: c.parse_primary()
		if c.err != '' {
			return -1
		}
		dst :: c.alloc_reg()
		c.emit(SInstr{
			op:  .neg
			dst: dst
			a:   reg
		})
		return dst
	}
	if shader_is_digit(next) || next == `.` {
		return c.parse_number()
	}
	name :: c.read_ident()
	if name == '' {
		c.err = 'shader: unexpected "${c.rest_of_source()}"'
		return -1
	}
	c.skip_ws()
	if c.peek() == `(` {
		return c.parse_call(name)
	}
	return c.ident_reg(name)
}

fn (c &ShaderCompiler) ident_reg(name string) int {
	input_slot :: shader_input_slot(c.kind, name)
	if input_slot >= 0 {
		dst :: c.alloc_reg()
		c.emit(SInstr{
			op:  .load_input
			dst: dst
			imm: input_slot
		})
		return dst
	}
	uniform_slot :: shader_uniform_slot(name)
	if uniform_slot >= 0 {
		dst :: c.alloc_reg()
		c.emit(SInstr{
			op:  .load_uniform
			dst: dst
			imm: uniform_slot
		})
		return dst
	}
	local_reg :: c.local_reg(name)
	if local_reg >= 0 {
		return local_reg
	}
	c.err = 'shader: unknown identifier "${name}"'
	return -1
}

// shader_input_slot returns the input index of `name` for `kind`, or `-1`.
fn shader_input_slot(kind ShaderKind, name string) int {
	if kind == .fragment {
		if name == 'v_color' {
			return 0
		}
		if name == 'v_uv' {
			return 1
		}
		if name == 'frag_coord' {
			return 2
		}
		return -1
	}
	if name == 'gid' {
		return 0
	}
	if name == 'img_size' {
		return 1
	}
	return -1
}

// shader_uniform_slot returns the uniform index of `name`, or `-1`.
fn shader_uniform_slot(name string) int {
	if name == 'tint' {
		return 0
	}
	return -1
}

fn (c &ShaderCompiler) parse_call(name string) int {
	c.pos++ // `(`
	is_texture :: name == 'texture'
	builtin_id :: shader_builtin_id(name)
	if !is_texture && builtin_id < 0 {
		c.err = 'shader: unknown function "${name}"'
		return -1
	}
	args := [4]int{}
	for i := 0; i < 4; i++ {
		args[i] = -1
	}
	arg_count := 0
	c.skip_ws()
	if c.peek() != `)` {
		for {
			if arg_count >= 4 {
				c.err = 'shader: too many arguments to a function (max 4)'
				return -1
			}
			arg_reg :: c.parse_expr()
			if c.err != '' {
				return -1
			}
			args[arg_count] = arg_reg
			arg_count++
			c.skip_ws()
			if c.eat(`,`) {
				continue
			}
			break
		}
	}
	c.skip_ws()
	if !c.eat(`)`) {
		c.err = 'shader: expected `)` after function arguments'
		return -1
	}
	if is_texture {
		if c.kind != .fragment {
			c.err = 'shader: `texture()` is only available in a fragment shader'
			return -1
		}
		if arg_count != 1 {
			c.err = 'shader: `texture()` takes one argument'
			return -1
		}
		dst :: c.alloc_reg()
		c.emit(SInstr{
			op:  .sample
			dst: dst
			a:   args[0]
		})
		return dst
	}
	expected_arg_count :: shader_builtin_arity(builtin_id)
	if arg_count != expected_arg_count {
		c.err = 'shader: this function takes ${expected_arg_count} argument(s), got ${arg_count}'
		return -1
	}
	dst :: c.alloc_reg()
	c.emit(SInstr{
		op:  .builtin
		dst: dst
		a:   args[0]
		b:   args[1]
		cc:  args[2]
		dd:  args[3]
		imm: builtin_id
	})
	return dst
}

// shader_builtin_id returns the `SBuiltin` id of `name`, or `-1`.
fn shader_builtin_id(name string) int {
	return match name {
		'mix' { int(SBuiltin.mix) }
		'clamp' { int(SBuiltin.clamp) }
		'min' { int(SBuiltin.fmin) }
		'max' { int(SBuiltin.fmax) }
		'abs' { int(SBuiltin.fabs) }
		'sqrt' { int(SBuiltin.fsqrt) }
		'floor' { int(SBuiltin.ffloor) }
		'fract' { int(SBuiltin.ffract) }
		'sin' { int(SBuiltin.fsin) }
		'cos' { int(SBuiltin.fcos) }
		'dot' { int(SBuiltin.dot) }
		'length' { int(SBuiltin.length) }
		'vec2' { int(SBuiltin.vec2) }
		'vec3' { int(SBuiltin.vec3) }
		'vec4' { int(SBuiltin.vec4) }
		'float' { int(SBuiltin.fscalar) }
		else { -1 }
	}
}

fn shader_builtin_arity(builtin_id int) int {
	return match SBuiltin(builtin_id) {
		.mix, .clamp, .vec3 { 3 }
		.fmin, .fmax, .dot, .vec2 { 2 }
		.vec4 { 4 }
		else { 1 }
	}
}

fn (c &ShaderCompiler) emit(instr SInstr) {
	c.instructions << instr
}

fn (c &ShaderCompiler) alloc_reg() int {
	if c.next_reg >= c_shader_max_regs {
		if c.err == '' {
			c.err = 'shader: out of registers (max ${c_shader_max_regs}). Simplify the shader'
		}
		return 0
	}
	reg :: c.next_reg
	c.next_reg++
	return reg
}

fn (c &ShaderCompiler) local_reg_or_alloc(name string) int {
	existing_reg :: c.local_reg(name)
	if existing_reg >= 0 {
		return existing_reg
	}
	if c.local_count >= c.locals.len {
		c.err = 'shader: too many locals (max ${c.locals.len})'
		return 0
	}
	reg :: c.alloc_reg()
	c.locals[c.local_count] = ShaderLocal{
		name: name
		reg:  reg
	}
	c.local_count++
	return reg
}

// local_reg returns the register of local `name`, or `-1`.
fn (c &ShaderCompiler) local_reg(name string) int {
	for i := 0; i < c.local_count; i++ {
		if c.locals[i].name == name {
			return c.locals[i].reg
		}
	}
	return -1
}

fn (c &ShaderCompiler) parse_number() int {
	start :: c.pos
	has_dot := false
	for c.pos < int(c.source.len) {
		next :: c.source[c.pos]
		if shader_is_digit(next) || (next == `.` && !has_dot) {
			has_dot = has_dot || next == `.`
			c.pos++
		} else {
			break
		}
	}
	literal :: c.source_slice(start, c.pos)
	value :: shader_atof(literal)
	const_index :: c.consts.len
	c.consts << SVec4{
		x: value
		y: value
		z: value
		w: value
	}
	dst :: c.alloc_reg()
	c.emit(SInstr{
		op:  .load_const
		dst: dst
		imm: const_index
	})
	return dst
}

// shader_swizzle_pattern packs `swizzle` into 4 lanes of 3 bits and a broadcast flag at bit 12, or returns `-1`.
// A single component (`.x`) broadcasts, `.rgb`/`.xy` place the lanes and set the rest to `c_shader_zero_lane`.
fn shader_swizzle_pattern(swizzle string) int {
	lane_count :: int(swizzle.len)
	if lane_count == 0 || lane_count > 4 {
		return -1
	}
	lanes := [4]int{}
	for i := 0; i < 4; i++ {
		lanes[i] = c_shader_zero_lane
	}
	for i := 0; i < lane_count; i++ {
		lane :: shader_lane_of(swizzle[i])
		if lane < 0 {
			return -1
		}
		lanes[i] = lane
	}
	broadcast :: if lane_count == 1 { 1 } else { 0 }
	pattern := 0
	for i := 0; i < 4; i++ {
		pattern = pattern | (lanes[i] << (i * 3))
	}
	pattern = pattern | (broadcast << 12)
	return pattern
}

fn shader_pattern_lane(pattern int, index int) int {
	return (pattern >> (index * 3)) & 7
}

fn shader_pattern_broadcasts(pattern int) bool {
	return ((pattern >> 12) & 1) == 1
}

// shader_lane_of returns the lane index 0-3 of swizzle character `component`, or `-1`.
fn shader_lane_of(component u8) int {
	if component == `x` || component == `r` {
		return 0
	}
	if component == `y` || component == `g` {
		return 1
	}
	if component == `z` || component == `b` {
		return 2
	}
	if component == `w` || component == `a` {
		return 3
	}
	return -1
}

// read_ident reads an identifier `[A-Za-z_][A-Za-z0-9_]*`, or returns '' if none.
fn (c &ShaderCompiler) read_ident() string {
	c.skip_ws()
	start :: c.pos
	if c.pos >= int(c.source.len) {
		return ''
	}
	if !shader_is_alpha(c.source[c.pos]) {
		return ''
	}
	c.pos++
	for c.pos < int(c.source.len) {
		next :: c.source[c.pos]
		if shader_is_alpha(next) || shader_is_digit(next) {
			c.pos++
		} else {
			break
		}
	}
	return c.source_slice(start, c.pos)
}

// skip_ws skips spaces, tabs, newlines and `//` line comments.
fn (c &ShaderCompiler) skip_ws() {
	source :: c.source
	for c.pos < int(source.len) {
		next :: source[c.pos]
		if next == ` ` || next == `\t` || next == `\n` || next == `\r` {
			c.pos++
			continue
		}
		if next == `/` && c.pos + 1 < int(source.len) && source[c.pos + 1] == `/` {
			for c.pos < int(source.len) && source[c.pos] != `\n` {
				c.pos++
			}
			continue
		}
		break
	}
}

// peek returns the current byte, or 0 at the end.
fn (c &ShaderCompiler) peek() u8 {
	if c.pos >= int(c.source.len) {
		return 0
	}
	return c.source[c.pos]
}

fn (c &ShaderCompiler) eat(expected u8) bool {
	if c.peek() == expected {
		c.pos++
		return true
	}
	return false
}

fn shader_is_alpha(ch u8) bool {
	return (ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || ch == `_`
}

fn shader_is_digit(ch u8) bool {
	return ch >= `0` && ch <= `9`
}

// source_slice returns a view of the source bytes [`start`, `end`), valid while the source is.
fn (c &ShaderCompiler) source_slice(start int, end int) string {
	return string{
		str: &u8(usize(c.source.str) + usize(start))
		len: u32(end - start)
	}
}

fn (c &ShaderCompiler) rest_of_source() string {
	end := c.pos + 12
	if end > int(c.source.len) {
		end = int(c.source.len)
	}
	return c.source_slice(c.pos, end)
}

// shader_atof parses a non-negative decimal float from `literal`.
fn shader_atof(literal string) f32 {
	value := f32(0.0)
	i := 0
	for i < int(literal.len) && literal[i] != `.` {
		value = (value * 10.0) + f32(int(literal[i]) - 48)
		i++
	}
	if i < int(literal.len) && literal[i] == `.` {
		i++
		scale := f32(0.1)
		for i < int(literal.len) {
			value += f32(int(literal[i]) - 48) * scale
			scale = scale / 10.0
			i++
		}
	}
	return value
}

// shader_write_reg writes the register reference `r<reg>`.
fn shader_write_reg(builder strings.Builder, reg int) {
	builder.write_byte(`r`)
	shader_write_int(builder, reg)
}

fn shader_write_reg_x(builder strings.Builder, reg int) {
	shader_write_reg(builder, reg)
	builder.write_string('.x')
}

// shader_write_binop writes `r<reg_a> <op> r<reg_b>`.
fn shader_write_binop(builder strings.Builder, reg_a int, op string, reg_b int) {
	shader_write_reg(builder, reg_a)
	builder.write_byte(` `)
	builder.write_string(op)
	builder.write_byte(` `)
	shader_write_reg(builder, reg_b)
}

fn shader_instr_arg(instr SInstr, index int) int {
	if index == 0 {
		return instr.a
	}
	if index == 1 {
		return instr.b
	}
	if index == 2 {
		return instr.cc
	}
	return instr.dd
}

// shader_write_call writes the call `<name>(r<a>, ...)` of the first `arg_count` argument registers of `instr`.
fn shader_write_call(builder strings.Builder, name string, instr SInstr, arg_count int) {
	builder.write_string(name)
	builder.write_byte(`(`)
	for i := 0; i < arg_count; i++ {
		if i > 0 {
			builder.write_string(', ')
		}
		shader_write_reg(builder, shader_instr_arg(instr, i))
	}
	builder.write_byte(`)`)
}

fn shader_write_const(builder strings.Builder, vec4_type string, value SVec4) {
	builder.write_string(vec4_type)
	builder.write_byte(`(`)
	shader_write_float(builder, value.x)
	builder.write_string(', ')
	shader_write_float(builder, value.y)
	builder.write_string(', ')
	shader_write_float(builder, value.z)
	builder.write_string(', ')
	shader_write_float(builder, value.w)
	builder.write_byte(`)`)
}

// shader_write_xs_padded writes the `.x` lanes of the first `arg_count` argument registers of `instr`, padded
// with `0.0` to four comma separated lanes.
fn shader_write_xs_padded(builder strings.Builder, instr SInstr, arg_count int) {
	for i := 0; i < 4; i++ {
		if i > 0 {
			builder.write_string(', ')
		}
		if i < arg_count {
			shader_write_reg_x(builder, shader_instr_arg(instr, i))
		} else {
			builder.write_string('0.0')
		}
	}
}

fn shader_write_swizzle_lanes(builder strings.Builder, vec4_type string, reg int, pattern int) {
	builder.write_string(vec4_type)
	builder.write_byte(`(`)
	for i := 0; i < 4; i++ {
		if i > 0 {
			builder.write_string(', ')
		}
		shader_write_swizzle_lane(builder, reg, shader_pattern_lane(pattern, i))
	}
	builder.write_byte(`)`)
}

// shader_write_swizzle_lane writes `r<reg>.<lane>`, or `0.0` for `c_shader_zero_lane`.
fn shader_write_swizzle_lane(builder strings.Builder, reg int, lane int) {
	if lane == c_shader_zero_lane {
		builder.write_string('0.0')
		return
	}
	shader_write_reg(builder, reg)
	builder.write_byte(`.`)
	builder.write_byte(shader_lane_char(lane))
}

fn shader_lane_char(lane int) u8 {
	if lane == 0 {
		return `x`
	}
	if lane == 1 {
		return `y`
	}
	if lane == 2 {
		return `z`
	}
	return `w`
}

// shader_write_int writes a non-negative integer.
fn shader_write_int(builder strings.Builder, value int) {
	if value == 0 {
		builder.write_byte(`0`)
		return
	}
	digits := [16]u8{}
	remaining := value
	digit_count := 0
	for remaining > 0 {
		digits[digit_count] = u8(48 + (remaining % 10))
		remaining = remaining / 10
		digit_count++
	}
	for i := digit_count - 1; i >= 0; i-- {
		builder.write_byte(digits[i])
	}
}

// shader_write_float writes a float with six fractional digits.
fn shader_write_float(builder strings.Builder, value f32) {
	magnitude := value
	if magnitude < 0.0 {
		builder.write_byte(`-`)
		magnitude = -magnitude
	}
	whole :: int(magnitude)
	shader_write_int(builder, whole)
	builder.write_byte(`.`)
	fraction := magnitude - f32(whole)
	for i := 0; i < 6; i++ {
		fraction = fraction * 10.0
		digit :: int(fraction)
		builder.write_byte(u8(48 + digit))
		fraction = fraction - f32(digit)
	}
}

// shader_write_arith writes the right hand side of a `move`, `neg`, `add`, `sub`, `mul` or `div` instruction, or
// returns `false` for any other op.
fn shader_write_arith(builder strings.Builder, instr SInstr) bool {
	if instr.op == .move {
		shader_write_reg(builder, instr.a)
	} else if instr.op == .neg {
		builder.write_byte(`-`)
		shader_write_reg(builder, instr.a)
	} else if instr.op == .add {
		shader_write_binop(builder, instr.a, '+', instr.b)
	} else if instr.op == .sub {
		shader_write_binop(builder, instr.a, '-', instr.b)
	} else if instr.op == .mul {
		shader_write_binop(builder, instr.a, '*', instr.b)
	} else if instr.op == .div {
		shader_write_binop(builder, instr.a, '/', instr.b)
	} else {
		return false
	}
	return true
}

// shader_component_wise_fn_name returns the GLSL and WGSL name of a component wise builtin, or '' for the others.
fn shader_component_wise_fn_name(builtin SBuiltin) string {
	if builtin == .mix {
		return 'mix'
	}
	if builtin == .clamp {
		return 'clamp'
	}
	if builtin == .fmin {
		return 'min'
	}
	if builtin == .fmax {
		return 'max'
	}
	if builtin == .fabs {
		return 'abs'
	}
	if builtin == .fsqrt {
		return 'sqrt'
	}
	if builtin == .ffloor {
		return 'floor'
	}
	if builtin == .ffract {
		return 'fract'
	}
	if builtin == .fsin {
		return 'sin'
	}
	if builtin == .fcos {
		return 'cos'
	}
	return ''
}

fn shader_write_builtin(builder strings.Builder, vec4_type string, instr SInstr) {
	builtin :: SBuiltin(instr.imm)
	fn_name :: shader_component_wise_fn_name(builtin)
	if fn_name != '' {
		shader_write_call(builder, fn_name, instr, shader_builtin_arity(instr.imm))
		return
	}
	builder.write_string(vec4_type)
	builder.write_byte(`(`)
	if builtin == .dot {
		shader_write_call(builder, 'dot', instr, 2)
	} else if builtin == .length {
		shader_write_call(builder, 'length', instr, 1)
	} else if builtin == .vec2 || builtin == .vec3 || builtin == .vec4 {
		shader_write_xs_padded(builder, instr, shader_builtin_arity(instr.imm))
	} else if builtin == .fscalar {
		shader_write_reg_x(builder, instr.a)
	} else {
		builder.write_string('0.0')
	}
	builder.write_byte(`)`)
}
