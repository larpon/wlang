// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

enum VKind {
	top
	int32
	float32
	int64
	float64
	null_ref
	object
	uninit
	uninit_this
}

struct VType {
	kind   VKind
	name   string // internal class name / array descriptor of `.object` or `.uninit`
	new_pc int // pc of the `new` of an `.uninit`
}

fn (t VType) slot_count() int {
	return if t.kind == .int64 || t.kind == .float64 { 2 } else { 1 }
}

fn (t VType) move_kind() MoveKind {
	return match t.kind {
		.int64, .float64 { .wide }
		.int32, .float32, .top { .single }
		else { .object }
	}
}

fn (t VType) is_same(o VType) bool {
	return t.kind == o.kind && t.name == o.name && t.new_pc == o.new_pc
}

fn vtype(kind VKind) VType {
	return VType{
		kind: kind
	}
}

fn object_vtype(name string) VType {
	return VType{
		kind: .object
		name: name
	}
}

// desc_vtype returns verifier type of field descriptor `desc`.
fn desc_vtype(desc string, a mem.Allocator) VType {
	return match desc[0] {
		`Z`, `B`, `C`, `S`, `I` { vtype(.int32) }
		`J` { vtype(.int64) }
		`F` { vtype(.float32) }
		`D` { vtype(.float64) }
		`V` { vtype(.top) }
		else { object_vtype(internal_name(desc, a)) }
	}
}

fn desc_move_kind(desc string) MoveKind {
	return match desc[0] {
		`J`, `D` { .wide }
		`L`, `[` { .object }
		else { .single }
	}
}

fn desc_slot_count(desc string) int {
	return if desc[0] == `J` || desc[0] == `D` { 2 } else { 1 }
}

struct MethodDesc {
	params []string
	ret    string
}

fn parse_method_desc(desc string, a mem.Allocator) MethodDesc {
	params := []string{@allocator: a}
	i := 1
	for i < desc.len && desc[i] != `)` {
		start :: i
		for desc[i] == `[` {
			i++
		}
		if desc[i] == `L` {
			for desc[i] != `;` {
				i++
			}
		}
		i++
		params << desc.substr(start, i, a)
	}
	return MethodDesc{
		params: params
		ret:    desc.substr(i + 1, int(desc.len), a)
	}
}

fn (m &MethodDesc) param_slots() int {
	total := 0
	for p in m.params {
		total += desc_slot_count(p)
	}
	return total
}

struct Frame {
	is_set bool
	locals []VType
	stack  []VType
}

fn (f &Frame) clone_frame(a mem.Allocator) Frame {
	locals := []VType{cap: f.locals.len, @allocator: a}
	for t in f.locals {
		locals << t
	}
	stack := []VType{cap: f.stack.len + 4, @allocator: a}
	for t in f.stack {
		stack << t
	}
	return Frame{
		is_set: true
		locals: locals
		stack:  stack
	}
}

fn (f &Frame) push(t VType) {
	f.stack << t
}

fn (f &Frame) pop_entry() VType {
	if f.stack.len == 0 {
		return vtype(.top)
	}
	t :: f.stack[f.stack.len - 1]
	f.stack.delete(f.stack.len - 1)
	return t
}

fn (f &Frame) pop_n(n int) {
	for _ in 0..n {
		f.pop_entry()
	}
}

// peek returns entry `n` from the top of the stack. `0` = top.
fn (f &Frame) peek(n int) VType {
	return f.stack[f.stack.len - 1 - n]
}

fn (f &Frame) depth() int {
	total := 0
	for t in f.stack {
		total += t.slot_count()
	}
	return total
}

fn (f &Frame) slot_of(n int) int {
	return f.depth() - f.top_slots(n + 1)
}

fn (f &Frame) top_slots(n int) int {
	total := 0
	for i in 0..n {
		total += f.stack[f.stack.len - 1 - i].slot_count()
	}
	return total
}

fn (f &Frame) set_local(n int, t VType) {
	if n > 0 && f.locals[n - 1].slot_count() == 2 {
		f.locals[n - 1] = vtype(.top)
	}
	f.locals[n] = t
	if t.slot_count() == 2 {
		f.locals[n + 1] = vtype(.top)
	}
}

fn merge_vtype(x VType, y VType) VType {
	if x.is_same(y) {
		return x
	}
	if x.kind == .null_ref && y.kind == .object {
		return y
	}
	if y.kind == .null_ref && x.kind == .object {
		return x
	}
	if x.kind == .object && y.kind == .object {
		return object_vtype('java/lang/Object')
	}
	return vtype(.top)
}

// merge_into merges `from` into `to` and returns `true` if `to` changed.
fn merge_into(to &Frame, from &Frame, a mem.Allocator) !bool {
	if !to.is_set {
		*to = from.clone_frame(a)
		return true
	}
	if to.stack.len != from.stack.len {
		return error('stack height mismatch at a branch target')
	}
	has_changed := false
	for i in 0..to.locals.len {
		merged :: merge_vtype(to.locals[i], from.locals[i])
		if !merged.is_same(to.locals[i]) {
			to.locals[i] = merged
			has_changed = true
		}
	}
	for i in 0..to.stack.len {
		merged :: merge_vtype(to.stack[i], from.stack[i])
		if !merged.is_same(to.stack[i]) {
			to.stack[i] = merged
			has_changed = true
		}
	}
	return has_changed
}

struct DupForm {
	taken_count int
	order       [6]int // new entries (bottom first)
	order_len   int
}

fn make_dup_form(count int, order ...int) DupForm {
	form := DupForm{
		taken_count: count
		order_len:   order.len
	}
	for i, v in order {
		form.order[i] = v
	}
	return form
}

// dup_form returns stack rearrangement of `dup*` or `swap` opcode `op` on stack `f`.
fn dup_form(op int, f &Frame) DupForm {
	top_size :: f.peek(0).slot_count()
	second_size :: if f.stack.len > 1 { f.peek(1).slot_count() } else { 0 }
	third_size :: if f.stack.len > 2 { f.peek(2).slot_count() } else { 0 }
	match op {
		0x59 {
			return make_dup_form(1, 0, 0)
		}
		0x5a {
			return make_dup_form(2, 1, 0, 1)
		}
		0x5b {
			if second_size == 2 {
				return make_dup_form(2, 1, 0, 1)
			}
			return make_dup_form(3, 2, 0, 1, 2)
		}
		0x5c {
			if top_size == 2 {
				return make_dup_form(1, 0, 0)
			}
			return make_dup_form(2, 0, 1, 0, 1)
		}
		0x5d {
			if top_size == 2 {
				return make_dup_form(2, 1, 0, 1)
			}
			return make_dup_form(3, 1, 2, 0, 1, 2)
		}
		0x5e {
			if top_size == 2 && second_size == 2 {
				return make_dup_form(2, 1, 0, 1)
			}
			if top_size == 2 {
				return make_dup_form(3, 2, 0, 1, 2)
			}
			if third_size == 2 {
				return make_dup_form(3, 1, 2, 0, 1, 2)
			}
			return make_dup_form(4, 2, 3, 0, 1, 2, 3)
		}
		else {
			return make_dup_form(2, 1, 0)
		}
	}
}

fn code_u16(code []u8, at int) int {
	return (int(code[at]) << 8) | int(code[at + 1])
}

fn code_i16(code []u8, at int) int {
	return int(i16(u16(code_u16(code, at))))
}

fn code_i32(code []u8, at int) int {
	return int(i32((u32(code[at]) << 24) | (u32(code[at + 1]) << 16) | (u32(code[at + 2]) << 8) | u32(code[at + 3])))
}

// insn_length returns the length of JVM instruction at `pc` in bytes.
fn insn_length(code []u8, pc int) int {
	op :: int(code[pc])
	match op {
		0x10, 0x12, 0x15, 0x16, 0x17, 0x18, 0x19, 0x36, 0x37, 0x38, 0x39, 0x3a, 0xa9, 0xbc {
			return 2
		}
		0x11, 0x13, 0x14, 0x84, 0xa7, 0xa8, 0xc6, 0xc7, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xbb, 0xbd, 0xc0, 0xc1 {
			return 3
		}
		0xc5 {
			return 4
		}
		0xb9, 0xba, 0xc8, 0xc9 {
			return 5
		}
		0xc4 {
			return if code[pc + 1] == u8(0x84) { 6 } else { 4 }
		}
		0xaa {
			base :: pc + 1 + (3 - pc % 4)
			low :: code_i32(code, base + 4)
			high :: code_i32(code, base + 8)
			return base - pc + 12 + 4 * (high - low + 1)
		}
		0xab {
			base :: pc + 1 + (3 - pc % 4)
			return base - pc + 8 + 8 * code_i32(code, base + 4)
		}
		else {
			if op >= 0x99 && op <= 0xa6 {
				return 3
			}
			return 1
		}
	}
}

fn switch_base(pc int) int {
	return pc + 1 + (3 - pc % 4)
}
