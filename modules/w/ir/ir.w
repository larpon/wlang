// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

$load './analyze.w'
$load './promote.w'
$load './abi.w'
$load './irgen.w'
$load './irgen_expr.w'
$load './irgen_call.w'
$load './program.w'
$load './dump.w'

// align_up returns `n` rounded up to a multiple of `align`.
pub fn align_up(n int, align int) int {
	if align <= 1 {
		return n
	}
	return (n + align - 1) / align * align
}

pub enum RegClass {
	gp
	f32
	f64
}

// Op is an IR operation. `dst`, `a` and `b` are IR registers, `imm` and `aux` are operands.
pub enum Op {
	nop
	iconst // dst = imm
	fconst // dst = float of the bits `imm`
	mov // dst = a, of the same class
	slot_addr // dst = address of frame slot `aux` + imm
	data_addr // dst = address of the program data at `imm`
	global_addr // dst = address of the program globals at `imm`
	fn_addr // dst = address of the code of fn `aux`
	add
	sub
	mul
	sdiv
	udiv
	srem
	urem
	and
	or
	xor
	shl
	shr
	sar
	neg // dst = -a
	not // dst = ~a
	sext // dst = low `aux` bytes of a, sign extended
	zext // dst = low `aux` bytes of a, zero extended
	setcc // dst = a <cc `aux`> b ? 1 : 0
	fadd
	fsub
	fmul
	fdiv
	fneg
	fsetcc // dst = a <cc `aux`> b ? 1 : 0, `false` for a NaN except `ne`
	i2f // float dst = signed a
	u2f // float dst = unsigned a
	f2i // dst = float a, truncated to a signed integer
	f2u // dst = float a, truncated to an unsigned integer
	f2f // dst = a converted to the float class of dst
	bits2f // float dst = bits of a
	f2bits // dst = bits of float a
	load // dst = `aux` bytes at a + imm, sign extended if `signed`
	store // `aux` bytes at a + imm = b
	memcpy // `imm` bytes at a = `imm` bytes at b
	memzero // `imm` bytes at a = 0
	label // label `aux`
	jmp // jump to label `aux`
	jz // jump to label `aux` if a == 0
	jnz // jump to label `aux` if a != 0
	call // call `Func.calls[aux]`
	ret // return a, or nothing if a < 0
	trap // unreachable
}

// Cond is the condition of `setcc` and `fsetcc`.
pub enum Cond {
	eq
	ne
	lt // signed
	le
	gt
	ge
	ult // unsigned
	ule
	ugt
	uge
}

pub struct Inst {
	op     Op
	dst    int = -1
	a      int = -1
	b      int = -1
	imm    i64
	aux    int
	signed bool
}

pub enum ArgKind {
	none
	gp
	f32
	f64
	mem
}

// EightClass is the System V class of an eightbyte of an aggregate.
enum EightClass {
	none
	integer
	sse
}

// AggAbi is the System V classification of an aggregate of `size` bytes.
pub struct AggAbi {
	size      int
	align     int
	in_memory bool // `true` if a call passes the aggregate in memory, else in registers of `classes`
	classes   [2]EightClass
	hfa       ArgKind // `.f32` or `.f64` for an aggregate of 1 to 4 floats of one type, else `.none`
	hfa_n     int // number of floats of an `hfa`
}

pub struct CallArg {
	reg         int
	kind        ArgKind
	agg         AggAbi
	is_64bit    bool // `true` for a 64-bit integer, 2 registers on arm32
	scalar_size int // bytes of a `.gp`, `.f32` or `.f64` value, `0` for 8, Apple's arm64 ABI packs stack arguments
}

enum CallKind {
	direct // W fn of the program
	indirect // code address in a register
	extern // C symbol
}

pub struct Call {
	kind        CallKind
	fn_index    int
	target_reg  int = -1
	addr        u64
	args        []CallArg
	ret_kind    ArgKind
	ret_reg     int = -1
	ret_agg     AggAbi
	is_c        bool // `true` for C fn, varargs fn needs the number of vector registers in `al`
	is_variadic bool // `true` for a variadic C fn, arm32 passes its float arguments in integer registers
	fixed_n     int = -1 // number of fixed arguments of a variadic C fn, `-1` if unknown or not variadic
	sym         string // C symbol of an `.extern` call
	lib         string // library of C symbol, `wasi_snapshot_preview1` for WASI imports
}

struct Slot {
	size  int
	align int
}

struct Param {
	kind        ArgKind
	slot        int
	agg         AggAbi
	reg         int = -1 // slot promotion register, see `promote_slots`
	is_64bit    bool // `true` for a 64-bit integer, 2 registers on arm32
	scalar_size int // bytes of a `.gp`, `.f32` or `.f64` value, `0` for 8
}

pub struct Func {
	name       string
	insts      []Inst
	classes    []RegClass // of each register
	slots      []Slot
	calls      []Call
	params     []Param
	ret_kind   ArgKind
	ret_agg    AggAbi
	env_slot   int = -1 // slot of the closure environment, `r11` has its address on entry, `-1` if none
	env_reg    int = -1 // the register `env_slot` is promoted to
	is_c_entry bool // `true` for a fn C calls, the entry and the C callbacks
	label_n    int
	allocator  mem.Allocator
}

fn new_func(name string, al mem.Allocator) &Func {
	return &Func{
		name:       name
		insts:      []Inst{cap: 64, @allocator: al}
		classes:    []RegClass{cap: 64, @allocator: al}
		slots:      []Slot{@allocator: al}
		calls:      []Call{@allocator: al}
		params:     []Param{@allocator: al}
		allocator:  al
		@allocator: al
	}
}

pub fn (f &Func) new_reg(class RegClass) int {
	f.classes << class
	return f.classes.len - 1
}

fn (f &Func) new_slot(size int, align int) int {
	f.slots << Slot{
		size:  if size < 1 { 1 } else { size }
		align: if align < 1 { 1 } else { align }
	}
	return f.slots.len - 1
}

pub fn (f &Func) new_label() int {
	f.label_n++
	return f.label_n
}

pub fn (f &Func) emit(inst Inst) {
	f.insts << inst
}

pub fn (f &Func) iconst(v i64) int {
	r := f.new_reg(.gp)
	f.emit(Inst{
		op:  .iconst
		dst: r
		imm: v
	})
	return r
}

pub fn (f &Func) binop(op Op, a int, b int) int {
	r := f.new_reg(f.classes[a])
	f.emit(Inst{
		op:  op
		dst: r
		a:   a
		b:   b
	})
	return r
}

fn (f &Func) unop(op Op, a int) int {
	r := f.new_reg(f.classes[a])
	f.emit(Inst{
		op:  op
		dst: r
		a:   a
	})
	return r
}

pub fn (f &Func) setcc(cond Cond, a int, b int) int {
	r := f.new_reg(.gp)
	f.emit(Inst{
		op:  if f.classes[a] == .gp { .setcc } else { .fsetcc }
		dst: r
		a:   a
		b:   b
		aux: int(cond)
	})
	return r
}

pub fn (f &Func) slot_addr(slot int) int {
	r := f.new_reg(.gp)
	f.emit(Inst{
		op:  .slot_addr
		dst: r
		aux: slot
	})
	return r
}

pub fn (f &Func) load(class RegClass, addr int, off int, size int, signed bool) int {
	r := f.new_reg(class)
	f.emit(Inst{
		op:     .load
		dst:    r
		a:      addr
		imm:    off
		aux:    size
		signed: signed
	})
	return r
}

pub fn (f &Func) store(addr int, off int, value int, size int) {
	f.emit(Inst{
		op:  .store
		a:   addr
		b:   value
		imm: off
		aux: size
	})
}

pub fn (f &Func) memcpy(dst int, src int, size int) {
	if size <= 0 {
		return
	}
	f.emit(Inst{
		op:  .memcpy
		a:   dst
		b:   src
		imm: size
	})
}

fn (f &Func) memzero(dst int, size int) {
	if size <= 0 {
		return
	}
	f.emit(Inst{
		op:  .memzero
		a:   dst
		imm: size
	})
}

pub fn (f &Func) label(l int) {
	f.emit(Inst{
		op:  .label
		aux: l
	})
}

pub fn (f &Func) jmp(l int) {
	f.emit(Inst{
		op:  .jmp
		aux: l
	})
}

pub fn (f &Func) jz(a int, l int) {
	f.emit(Inst{
		op:  .jz
		a:   a
		aux: l
	})
}

fn (f &Func) jnz(a int, l int) {
	f.emit(Inst{
		op:  .jnz
		a:   a
		aux: l
	})
}

fn (f &Func) mov(dst int, a int) {
	f.emit(Inst{
		op:  .mov
		dst: dst
		a:   a
	})
}

pub fn (f &Func) call(c Call) {
	f.calls << c
	f.emit(Inst{
		op:  .call
		aux: f.calls.len - 1
	})
}

// is_terminated returns `true` if the last instruction does not fall through.
pub fn (f &Func) is_terminated() bool {
	if f.insts.len == 0 {
		return false
	}
	op :: f.insts[f.insts.len - 1].op
	return op == .ret || op == .jmp || op == .trap
}
