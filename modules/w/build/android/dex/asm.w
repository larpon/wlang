// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

c_scratch_regs :: 4

enum Format {
	f10x
	f12x
	f11n
	f11x
	f20t
	f22x
	f21t
	f21s
	f21h
	f21c
	f23x
	f22b
	f22t
	f22s
	f22c
	f32x
	f31i
	f3rc
	f51l
	goto_any // `goto`, `goto/16` or `goto/32`
	string_any // `const-string` or `const-string/jumbo`
	label
	packed_payload
	sparse_payload
}

enum RefKind {
	no_ref
	string_ref
	type_ref
	field_ref
	method_ref
}

enum MoveKind {
	single
	wide
	object
}

struct DInsn {
	op          int
	format      Format
	reg_a       int
	reg_b       int
	reg_c       int
	literal     i64
	ref_kind    RefKind
	pool_id     int
	label       int // branch target, payload label or label id of a `.label`
	keys        []int
	case_labels []int
	unit_count  int
	addr        int
	pad_units   int
}

struct CatchEntry {
	type_id int // pool type id, `-1` for all exceptions
	label   int
}

struct TryRange {
	start_label int
	end_label   int
	handlers    []CatchEntry
}

struct LabelLine {
	label int
	line  int
}

struct Asm {
	insns       []DInsn
	payloads    []DInsn
	next_label  int
	outs        int
	tries       []TryRange
	lines       []LabelLine
	label_addrs []int
	allocator   mem.Allocator
}

fn new_asm(first_label int, a mem.Allocator) &Asm {
	return &Asm{
		insns:      []DInsn{cap: 64, @allocator: a}
		payloads:   []DInsn{@allocator: a}
		next_label: first_label
		tries:      []TryRange{@allocator: a}
		lines:      []LabelLine{@allocator: a}
		allocator:  a
		@allocator: a
	}
}

fn (s &Asm) new_label() int {
	s.next_label++
	return s.next_label - 1
}

fn (s &Asm) emit(insn DInsn) {
	s.insns << insn
}

fn (s &Asm) put_label(id int) {
	s.emit(DInsn{
		op:     -1
		format: .label
		label:  id
	})
}

fn move_op(kind MoveKind) int {
	return match kind {
		.single { 0x01 }
		.wide { 0x04 }
		.object { 0x07 }
	}
}

fn (s &Asm) move(kind MoveKind, dst int, src int) {
	if dst == src {
		return
	}
	op :: move_op(kind)
	if dst < 16 && src < 16 {
		s.emit(DInsn{
			op:     op
			format: .f12x
			reg_a:  dst
			reg_b:  src
		})
	} else if dst < 256 {
		s.emit(DInsn{
			op:     op + 1
			format: .f22x
			reg_a:  dst
			reg_b:  src
		})
	} else {
		s.emit(DInsn{
			op:     op + 2
			format: .f32x
			reg_a:  dst
			reg_b:  src
		})
	}
}

fn (s &Asm) op11x(op int, reg int) {
	s.emit(DInsn{
		op:     op
		format: .f11x
		reg_a:  reg
	})
}

fn (s &Asm) op10x(op int) {
	s.emit(DInsn{
		op:     op
		format: .f10x
	})
}

fn (s &Asm) move_result(kind MoveKind, reg int) {
	s.op11x(match kind {
		.single { 0x0a }
		.wide { 0x0b }
		.object { 0x0c }
	}, reg)
}

fn (s &Asm) return_value(kind MoveKind, reg int) {
	s.op11x(match kind {
		.single { 0x0f }
		.wide { 0x10 }
		.object { 0x11 }
	}, reg)
}

fn (s &Asm) op23x(op int, reg_a int, reg_b int, reg_c int) {
	s.emit(DInsn{
		op:     op
		format: .f23x
		reg_a:  reg_a
		reg_b:  reg_b
		reg_c:  reg_c
	})
}

fn (s &Asm) op12x(op int, dst int, dst_kind MoveKind, src int, src_kind MoveKind) {
	from := src
	if src >= 16 {
		s.move(src_kind, 0, src)
		from = 0
	}
	to :: if dst >= 16 { 2 } else { dst }
	s.emit(DInsn{
		op:     op
		format: .f12x
		reg_a:  to
		reg_b:  from
	})
	if to != dst {
		s.move(dst_kind, dst, to)
	}
}

fn (s &Asm) op22c(op int, reg_a int, kind_a MoveKind, is_dest bool, reg_b int, kind_b MoveKind, ref_kind RefKind, ref int) {
	b := reg_b
	if reg_b >= 16 {
		s.move(kind_b, 0, reg_b)
		b = 0
	}
	ra := reg_a
	if reg_a >= 16 {
		ra = 2
		if !is_dest {
			s.move(kind_a, 2, reg_a)
		}
	}
	s.emit(DInsn{
		op:       op
		format:   .f22c
		reg_a:    ra
		reg_b:    b
		ref_kind: ref_kind
		pool_id:  ref
	})
	if ra != reg_a && is_dest {
		s.move(kind_a, reg_a, 2)
	}
}

fn (s &Asm) op21c(op int, reg int, ref_kind RefKind, ref int) {
	s.emit(DInsn{
		op:       op
		format:   if ref_kind == .string_ref { .string_any } else { .f21c }
		reg_a:    reg
		ref_kind: ref_kind
		pool_id:  ref
	})
}

fn (s &Asm) if_test(op int, reg_a int, kind_a MoveKind, reg_b int, kind_b MoveKind, label int) {
	ra := reg_a
	if reg_a >= 16 {
		s.move(kind_a, 0, reg_a)
		ra = 0
	}
	rb := reg_b
	if reg_b >= 16 {
		s.move(kind_b, 1, reg_b)
		rb = 1
	}
	s.emit(DInsn{
		op:     op
		format: .f22t
		reg_a:  ra
		reg_b:  rb
		label:  label
	})
}

fn (s &Asm) if_zero(op int, reg int, label int) {
	s.emit(DInsn{
		op:     op
		format: .f21t
		reg_a:  reg
		label:  label
	})
}

fn (s &Asm) goto_label(label int) {
	s.emit(DInsn{
		op:         0x28
		format:     .goto_any
		label:      label
		unit_count: 1
	})
}

fn (s &Asm) invoke_range(op int, first int, count int, method_id int) {
	if count > s.outs {
		s.outs = count
	}
	s.emit(DInsn{
		op:       op
		format:   .f3rc
		reg_a:    count
		reg_c:    if count == 0 { 0 } else { first }
		ref_kind: if op == 0x25 { .type_ref } else { .method_ref }
		pool_id:  method_id
	})
}

fn (s &Asm) const32(reg int, value i32) {
	if reg < 16 && value >= -8 && value <= 7 {
		s.emit(DInsn{
			op:      0x12
			format:  .f11n
			reg_a:   reg
			literal: i64(value)
		})
	} else if value >= -32768 && value <= 32767 {
		s.emit(DInsn{
			op:      0x13
			format:  .f21s
			reg_a:   reg
			literal: i64(value)
		})
	} else if (value & 0xffff) == 0 {
		s.emit(DInsn{
			op:      0x15
			format:  .f21h
			reg_a:   reg
			literal: i64(value >> 16)
		})
	} else {
		s.emit(DInsn{
			op:      0x14
			format:  .f31i
			reg_a:   reg
			literal: i64(value)
		})
	}
}

fn (s &Asm) const64(reg int, value i64) {
	if value >= -32768 && value <= 32767 {
		s.emit(DInsn{
			op:      0x16
			format:  .f21s
			reg_a:   reg
			literal: value
		})
	} else if value >= -2147483648 && value <= 2147483647 {
		s.emit(DInsn{
			op:      0x17
			format:  .f31i
			reg_a:   reg
			literal: value
		})
	} else if (value & 0xffffffffffff) == 0 {
		s.emit(DInsn{
			op:      0x19
			format:  .f21h
			reg_a:   reg
			literal: value >> 48
		})
	} else {
		s.emit(DInsn{
			op:      0x18
			format:  .f51l
			reg_a:   reg
			literal: value
		})
	}
}

fn (s &Asm) switch_table(is_packed bool, reg int, keys []int, targets []int) {
	payload_label :: s.new_label()
	s.emit(DInsn{
		op:     if is_packed { 0x2b } else { 0x2c }
		format: .f31i
		reg_a:  reg
		label:  payload_label
	})
	s.payloads << DInsn{
		op:          -1
		format:      if is_packed { .packed_payload } else { .sparse_payload }
		reg_a:       s.insns.len - 1 // index of the switch insn
		label:       payload_label
		keys:        keys
		case_labels: targets
	}
}

fn fits_i8(v int) bool {
	return v >= -128 && v <= 127
}

fn fits_i16(v int) bool {
	return v >= -32768 && v <= 32767
}

fn (s &Asm) layout(p &Pool) int {
	for payload in s.payloads {
		s.insns << payload
	}
	s.payloads.clear()
	for i in 0..s.insns.len {
		insn := &s.insns[i]
		insn.unit_count = match insn.format {
			.f10x, .f12x, .f11n, .f11x { 1 }
			.f20t, .f22x, .f21t, .f21s, .f21h, .f21c, .f23x, .f22b, .f22t, .f22s, .f22c { 2 }
			.f32x, .f31i, .f3rc { 3 }
			.f51l { 5 }
			.goto_any { 1 }
			.string_any {
				if p.string_index[insn.pool_id] > 0xffff {
					3
				} else {
					2
				}
			}
			.label { 0 }
			.packed_payload { 4 + insn.case_labels.len * 2 }
			.sparse_payload { 2 + insn.keys.len * 4 }
		}
	}
	label_addr := []int{len: s.next_label, init: -1, @allocator: s.allocator}
	total := 0
	for {
		addr := 0
		for i in 0..s.insns.len {
			insn := &s.insns[i]
			if insn.format == .packed_payload || insn.format == .sparse_payload {
				insn.pad_units = addr % 2
				addr += insn.pad_units
			}
			insn.addr = addr
			if insn.format == .label || insn.format == .packed_payload || insn.format == .sparse_payload {
				label_addr[insn.label] = addr
			}
			addr += insn.unit_count
		}
		total = addr
		has_changed := false
		for i in 0..s.insns.len {
			insn := &s.insns[i]
			if insn.format != .goto_any {
				continue
			}
			offset :: label_addr[insn.label] - insn.addr
			need :: if offset != 0 && fits_i8(offset) {
				1
			} else if offset != 0 && fits_i16(offset) {
				2
			} else {
				3
			}
			if need > insn.unit_count {
				insn.unit_count = need
				has_changed = true
			}
		}
		if !has_changed {
			break
		}
	}
	s.label_addrs = label_addr
	return total
}

fn (s &Asm) label_address(label int) int {
	return s.label_addrs[label]
}

fn put_u32_units(out &[]u16, value u32) {
	out << u16(value & 0xffff)
	out << u16(value >> 16)
}

fn (s &Asm) encode(p &Pool, out &[]u16) ! {
	for insn in s.insns {
		op :: u16(insn.op & 0xff)
		ra :: u16(insn.reg_a)
		rb :: u16(insn.reg_b)
		index :: if insn.ref_kind == .no_ref { 0 } else { p.final_index(insn.ref_kind, insn.pool_id) }
		match insn.format {
			.label {}
			.f10x {
				out << op
			}
			.f12x {
				out << (op | (ra << 8) | (rb << 12))
			}
			.f11n {
				out << (op | (ra << 8) | (u16(insn.literal & 0xf) << 12))
			}
			.f11x {
				out << (op | (ra << 8))
			}
			.f22x {
				out << (op | (ra << 8))
				out << rb
			}
			.f32x {
				out << op
				out << ra
				out << rb
			}
			.f21t, .f22t {
				offset :: s.label_address(insn.label) - insn.addr
				if !fits_i16(offset) {
					return error('branch offset ${offset} is too large'@error)
				}
				if insn.format == .f21t {
					out << (op | (ra << 8))
				} else {
					out << (op | (ra << 8) | (rb << 12))
				}
				out << u16(offset & 0xffff)
			}
			.f21s, .f21h {
				out << (op | (ra << 8))
				out << u16(insn.literal & 0xffff)
			}
			.f21c {
				out << (op | (ra << 8))
				out << u16(index)
			}
			.string_any {
				if insn.unit_count == 3 {
					out << (u16(0x1b) | (ra << 8))
					put_u32_units(out, u32(index))
				} else {
					out << (op | (ra << 8))
					out << u16(index)
				}
			}
			.f23x {
				out << (op | (ra << 8))
				out << (rb | (u16(insn.reg_c) << 8))
			}
			.f22b {
				out << (op | (ra << 8))
				out << (rb | (u16(insn.literal & 0xff) << 8))
			}
			.f22s {
				out << (op | (ra << 8) | (rb << 12))
				out << u16(insn.literal & 0xffff)
			}
			.f22c {
				out << (op | (ra << 8) | (rb << 12))
				out << u16(index)
			}
			.f31i {
				out << (op | (ra << 8))
				if insn.op == 0x2b || insn.op == 0x2c {
					put_u32_units(out, u32(s.label_address(insn.label) - insn.addr))
				} else {
					put_u32_units(out, u32(insn.literal & 0xffffffff))
				}
			}
			.f3rc {
				out << (op | (ra << 8))
				out << u16(index)
				out << u16(insn.reg_c)
			}
			.f51l {
				out << (op | (ra << 8))
				value :: u64(insn.literal)
				for k in 0..4 {
					out << u16((value >> u64(16 * k)) & 0xffff)
				}
			}
			.f20t {
				panic('(${@code.file}:${@code.line}) unexpected 20t')
			}
			.goto_any {
				offset :: s.label_address(insn.label) - insn.addr
				if insn.unit_count == 1 {
					out << (u16(0x28) | (u16(offset & 0xff) << 8))
				} else if insn.unit_count == 2 {
					out << u16(0x29)
					out << u16(offset & 0xffff)
				} else {
					out << u16(0x2a)
					put_u32_units(out, u32(offset))
				}
			}
			.packed_payload, .sparse_payload {
				if insn.pad_units > 0 {
					out << u16(0)
				}
				switch_addr :: s.insns[insn.reg_a].addr
				if insn.format == .packed_payload {
					out << u16(0x0100)
					out << u16(insn.case_labels.len)
					put_u32_units(out, u32(insn.keys[0]))
				} else {
					out << u16(0x0200)
					out << u16(insn.case_labels.len)
					for key in insn.keys {
						put_u32_units(out, u32(key))
					}
				}
				for target in insn.case_labels {
					put_u32_units(out, u32(s.label_address(target) - switch_addr))
				}
			}
		}
	}
}
