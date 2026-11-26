// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

c_extra_stack_slots :: 3 // stack registers above `max_stack` for desugared `invokedynamic`

struct DexField {
	name        string
	desc        string
	access      int
	has_value   bool
	value       EValue
	annotations []DexAnnotation
}

struct DexMethod {
	name              string
	desc              string
	access            int
	emitter           &Asm // `nil` for `abstract` and `native` methods
	registers         int
	ins               int
	param_count       int
	annotations       []DexAnnotation
	param_annotations [][]DexAnnotation
	code_units        []u16
	code_off          int
	debug_off         int
}

struct DexClass {
	name        string
	access      int
	super_name  string
	interfaces  []string
	source_file string
	fields      []DexField
	methods     []DexMethod
	annotations []DexAnnotation
}

struct Converter {
	pool         &Pool
	min_api      int
	is_release   bool
	classes      []DexClass
	lambda_count int
	allocator    mem.Allocator
}

c_lambda_static :: 1 // `private static` method (package private)
c_lambda_receiver :: 2 // `private` instance method (`static` with receiver as first parameter)

struct MethodTranslator {
	conv        &Converter
	cls         &ClassFile
	method      &MethodInfo
	code        &Code
	frames      []Frame
	is_handler  []bool
	emitter     &Asm
	is_static   bool
	ins         int
	stack_base  int
	sync_reg    int
	locals_base int
	registers   int
	lambda_kind #[string]int
	allocator   mem.Allocator
}

fn (t &MethodTranslator) reg(slot int) int {
	return t.stack_base + slot
}

fn (t &MethodTranslator) local_reg(n int) int {
	if n < t.ins {
		return t.registers - t.ins + n
	}
	return t.locals_base + n - t.ins
}

fn (t &MethodTranslator) fail_msg(pc int, msg string) string {
	return '${t.cls.name}.${t.method.name}${t.method.desc} at pc ${pc}: ${msg}'@error
}

fn (conv &Converter) add_class(c &ClassFile) ! {
	a :: conv.allocator
	is_interface :: (c.access & c_acc_interface) != 0
	conv.lambda_count = 0
	lambda_kind := conv.lambda_bodies(c)
	dc := DexClass{
		name:        c.name
		access:      c.access & ~c_acc_synchronized
		super_name:  c.super_name
		interfaces:  c.interfaces
		source_file: c.source_file
		fields:      []DexField{@allocator: a}
		methods:     []DexMethod{@allocator: a}
		annotations: []DexAnnotation{@allocator: a}
	}
	for annotation in c.annotations {
		dc.annotations << annotation
	}
	conv.add_system_annotations(c, &dc.annotations)
	for f in c.fields {
		dc.fields << DexField{
			name:        f.name
			desc:        f.desc
			access:      f.access
			has_value:   f.has_value && (f.access & c_acc_static) != 0
			value:       f.value
			annotations: f.annotations
		}
	}
	for i in 0..c.methods.len {
		m := &c.methods[i]
		if is_interface && conv.min_api < 24 && m.has_code && m.name != '<clinit>' {
			return error('${c.name}.${m.name}${m.desc}: default and static interface methods need a min API of 24 or higher'@error)
		}
		dm := DexMethod{
			name:              m.name
			desc:              m.desc
			access:            m.access
			emitter:           nil
			param_count:       parse_method_desc(m.desc, a).params.len
			annotations:       m.annotations
			param_annotations: m.param_annotations
		}
		if m.name == '<init>' || m.name == '<clinit>' {
			dm.access |= c_acc_constructor
		}
		if m.has_code {
			if (dm.access & c_acc_synchronized) != 0 {
				dm.access = (dm.access & ~c_acc_synchronized) | c_acc_declared_synchronized
			}
			t := MethodTranslator{
				conv:        conv
				cls:         c
				method:      m
				code:        &m.code
				lambda_kind: lambda_kind
				allocator:   a
			}
			t.translate()!
			dm.emitter = t.emitter
			dm.registers = t.registers
			dm.ins = t.ins
		}
		key :: '${m.name}${m.desc}'@(a)
		if key in lambda_kind {
			dm.access &= ~c_acc_private
			if lambda_kind[key] == c_lambda_receiver {
				dm.access |= c_acc_static
				dm.desc = '(L${c.name};${m.desc.substr(1, int(m.desc.len), a)}'@(a)
				dm.param_count++
			}
		}
		dc.methods << dm
	}
	conv.classes << dc
}

fn (conv &Converter) add_system_annotations(c &ClassFile, list &[]DexAnnotation) {
	a :: conv.allocator
	members := []EValue{@allocator: a}
	has_enclosing_class := false
	for e in c.inner_classes {
		if e.inner == c.name {
			inner := DexAnnotation{
				visibility: c_visibility_system
				type_desc:  'Ldalvik/annotation/InnerClass;'
				names:      []string{@allocator: a}
				values:     []EValue{@allocator: a}
			}
			inner.names << 'accessFlags'
			inner.values << EValue{
				kind: c_value_int
				bits: u64(e.access)
			}
			inner.names << 'name'
			if e.name == '' {
				inner.values << EValue{
					kind: c_value_null
				}
			} else {
				inner.values << EValue{
					kind: c_value_string
					text: e.name
				}
			}
			list << inner
			if e.outer != '' {
				list << system_annotation('Ldalvik/annotation/EnclosingClass;', 'value', EValue{
					kind: c_value_type
					text: type_desc(e.outer, a)
				}, a)
				has_enclosing_class = true
			}
		} else if e.outer == c.name && e.inner != '' {
			members << EValue{
				kind: c_value_type
				text: type_desc(e.inner, a)
			}
		}
	}
	if c.enclosing_class != '' && !has_enclosing_class {
		if c.enclosing_method_name != '' {
			list << system_annotation('Ldalvik/annotation/EnclosingMethod;', 'value', EValue{
				kind:         c_value_method
				member_owner: c.enclosing_class
				member_name:  c.enclosing_method_name
				member_desc:  c.enclosing_method_desc
			}, a)
		} else {
			list << system_annotation('Ldalvik/annotation/EnclosingClass;', 'value', EValue{
				kind: c_value_type
				text: type_desc(c.enclosing_class, a)
			}, a)
		}
	}
	if members.len > 0 {
		list << system_annotation('Ldalvik/annotation/MemberClasses;', 'value', EValue{
			kind:   c_value_array
			values: members
		}, a)
	}
	if c.signature != '' {
		list << signature_annotation(c.signature, a)
	}
}

fn (t &MethodTranslator) translate() ! {
	a :: t.allocator
	code :: t.code
	m :: t.method
	t.is_static = (m.access & c_acc_static) != 0
	md :: parse_method_desc(m.desc, a)
	t.ins = md.param_slots() + if t.is_static { 0 } else { 1 }
	if code.max_locals < t.ins {
		return error(t.fail_msg(0, 'max_locals is below the parameter size'))
	}
	t.stack_base = c_scratch_regs
	t.sync_reg = t.stack_base + code.max_stack + c_extra_stack_slots
	t.locals_base = t.sync_reg + 1
	t.registers = t.locals_base + code.max_locals
	if t.sync_reg >= 256 {
		return error(t.fail_msg(0, 'the operand stack is too deep'))
	}
	t.analyze(&md)!
	code_len :: code.bytes.len
	t.emitter = new_asm(code_len + 1, a)
	emitter :: t.emitter
	is_sync :: (m.access & c_acc_synchronized) != 0
	if is_sync {
		if t.is_static {
			emitter.op21c(0x1c, t.sync_reg, .type_ref, t.conv.pool.type_id(type_desc(t.cls.name, a)))
		} else {
			emitter.move(.object, t.sync_reg, t.local_reg(0))
		}
		emitter.op11x(0x1d, t.sync_reg)
	}
	pc := 0
	for pc < code_len {
		emitter.put_label(pc)
		if t.frames[pc].is_set {
			if t.is_handler[pc] {
				emitter.op11x(0x0d, t.reg(0))
			}
			t.translate_insn(pc, &t.frames[pc])!
		}
		pc += insn_length(code.bytes, pc)
	}
	emitter.put_label(code_len)
	sync_label :: if is_sync { emitter.new_label() } else { -1 }
	t.add_tries(sync_label)
	if is_sync {
		emitter.put_label(sync_label)
		emitter.op11x(0x0d, t.reg(0))
		emitter.op11x(0x1e, t.sync_reg)
		emitter.op11x(0x27, t.reg(0))
	}
	if !t.conv.is_release {
		for line in code.lines {
			if line.pc < code_len {
				emitter.lines << LabelLine{
					label: line.pc
					line:  line.line
				}
			}
		}
	}
}

fn (t &MethodTranslator) add_tries(sync_label int) {
	a :: t.allocator
	code :: t.code
	bounds := []int{@allocator: a}
	if sync_label >= 0 {
		bounds << 0
		bounds << code.bytes.len
	}
	for h in code.handlers {
		if h.start !in bounds {
			bounds << h.start
		}
		if h.end !in bounds {
			bounds << h.end
		}
	}
	for i in 1..bounds.len {
		j := i
		for j > 0 && bounds[j - 1] > bounds[j] {
			tmp :: bounds[j]
			bounds[j] = bounds[j - 1]
			bounds[j - 1] = tmp
			j--
		}
	}
	for i in 0..bounds.len - 1 {
		start :: bounds[i]
		end :: bounds[i + 1]
		list := []CatchEntry{@allocator: a}
		has_catch_all := false
		for h in code.handlers {
			if has_catch_all || h.start > start || h.end < end || !t.frames[h.handler].is_set {
				continue
			}
			type_id :: if h.catch_type == '' {
				-1
			} else {
				t.conv.pool.type_id(type_desc(h.catch_type, a))
			}
			is_known := false
			for e in list {
				if e.type_id == type_id {
					is_known = true
				}
			}
			if is_known {
				continue
			}
			list << CatchEntry{
				type_id: type_id
				label:   h.handler
			}
			has_catch_all = type_id == -1
		}
		if sync_label >= 0 && !has_catch_all {
			list << CatchEntry{
				type_id: -1
				label:   sync_label
			}
		}
		if list.len == 0 {
			continue
		}
		tries := t.emitter.tries
		if tries.len > 0 && tries[tries.len - 1].end_label == start && is_same_catches(tries[tries.len - 1].handlers, list) {
			tries[tries.len - 1].end_label = end
			continue
		}
		t.emitter.tries << TryRange{
			start_label: start
			end_label:   end
			handlers:    list
		}
	}
}

fn is_same_catches(x []CatchEntry, y []CatchEntry) bool {
	if x.len != y.len {
		return false
	}
	for i in 0..x.len {
		if x[i].type_id != y[i].type_id || x[i].label != y[i].label {
			return false
		}
	}
	return true
}

fn (t &MethodTranslator) analyze(md &MethodDesc) ! {
	a :: t.allocator
	code :: t.code
	code_len :: code.bytes.len
	t.frames = []Frame{len: code_len, @allocator: a}
	t.is_handler = []bool{len: code_len, @allocator: a}
	for h in code.handlers {
		if h.handler >= code_len || h.start >= h.end || h.end > code_len {
			return error(t.fail_msg(h.handler, 'bad exception table entry'))
		}
		t.is_handler[h.handler] = true
	}
	init := Frame{
		is_set: true
		locals: []VType{len: code.max_locals, @allocator: a}
		stack:  []VType{@allocator: a}
	}
	n := 0
	if !t.is_static {
		init.locals[0] = if t.method.name == '<init>' {
			VType{
				kind: .uninit_this
				name: t.cls.name
			}
		} else {
			object_vtype(t.cls.name)
		}
		n = 1
	}
	for p in md.params {
		init.set_local(n, desc_vtype(p, a))
		n += desc_slot_count(p)
	}
	t.frames[0] = init
	work := []int{@allocator: a}
	in_work := []bool{len: code_len, @allocator: a}
	work << 0
	successors := []int{@allocator: a}
	for work.len > 0 {
		pc :: work[work.len - 1]
		work.delete(work.len - 1)
		in_work[pc] = false
		for h in code.handlers {
			if pc >= h.start && pc < h.end {
				handler_frame := Frame{
					is_set: true
					locals: t.frames[pc].locals
					stack:  []VType{@allocator: a}
				}
				handler_frame.stack << object_vtype(if h.catch_type == '' { 'java/lang/Throwable' } else { h.catch_type })
				if merge_into(&t.frames[h.handler], &handler_frame, a)! && !in_work[h.handler] {
					work << h.handler
					in_work[h.handler] = true
				}
			}
		}
		f := t.frames[pc].clone_frame(a)
		t.simulate(pc, &f)!
		successors.clear()
		t.add_successors(pc, &successors)
		for next in successors {
			if next < 0 || next >= code_len {
				return error(t.fail_msg(pc, 'branch target out of range'))
			}
			if merge_into(&t.frames[next], &f, a)! && !in_work[next] {
				work << next
				in_work[next] = true
			}
		}
	}
}

fn (t &MethodTranslator) add_successors(pc int, list &[]int) {
	code :: t.code.bytes
	op :: int(code[pc])
	if (op >= 0x99 && op <= 0xa7) || op == 0xc6 || op == 0xc7 {
		list << (pc + code_i16(code, pc + 1))
		if op == 0xa7 {
			return
		}
	} else if op == 0xc8 {
		list << (pc + code_i32(code, pc + 1))
		return
	} else if op == 0xaa || op == 0xab {
		base :: switch_base(pc)
		list << (pc + code_i32(code, base))
		if op == 0xaa {
			count :: code_i32(code, base + 8) - code_i32(code, base + 4) + 1
			for i in 0..count {
				list << (pc + code_i32(code, base + 12 + 4 * i))
			}
		} else {
			count :: code_i32(code, base + 4)
			for i in 0..count {
				list << (pc + code_i32(code, base + 12 + 8 * i))
			}
		}
		return
	} else if (op >= 0xac && op <= 0xb1) || op == 0xbf {
		return
	}
	list << (pc + insn_length(code, pc))
}

fn load_kind(k int) VKind {
	return match k {
		0 { .int32 }
		1 { .int64 }
		2 { .float32 }
		3 { .float64 }
		else { .object }
	}
}

fn (t &MethodTranslator) ldc_index(pc int) int {
	code :: t.code.bytes
	return if code[pc] == u8(0x12) { int(code[pc + 1]) } else { code_u16(code, pc + 1) }
}

// simulate simulates the JVM instruction at `pc` on frame `f`.
fn (t &MethodTranslator) simulate(pc int, f &Frame) ! {
	a :: t.allocator
	code :: t.code.bytes
	op := int(code[pc])
	index := 0
	if op == 0xc4 {
		op = int(code[pc + 1])
		index = code_u16(code, pc + 2)
	} else if (op >= 0x15 && op <= 0x19) || (op >= 0x36 && op <= 0x3a) || op == 0x84 {
		index = int(code[pc + 1])
	}
	cp :: t.cls.cp
	match op {
		0x00, 0x84, 0xa7, 0xc8, 0xb1 {}
		0x01 {
			f.push(vtype(.null_ref))
		}
		0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x10, 0x11 {
			f.push(vtype(.int32))
		}
		0x09, 0x0a {
			f.push(vtype(.int64))
		}
		0x0b, 0x0c, 0x0d {
			f.push(vtype(.float32))
		}
		0x0e, 0x0f {
			f.push(vtype(.float64))
		}
		0x12, 0x13, 0x14 {
			e :: cp[t.ldc_index(pc)]
			if e.tag != c_cp_integer && e.tag != c_cp_float && e.tag != c_cp_long && e.tag != c_cp_double && e.tag != c_cp_string
				&& e.tag != c_cp_class {
				return error(t.fail_msg(pc, 'unsupported ldc constant'))
			}
			f.push(match e.tag {
				c_cp_integer { vtype(.int32) }
				c_cp_float { vtype(.float32) }
				c_cp_long { vtype(.int64) }
				c_cp_double { vtype(.float64) }
				c_cp_string { object_vtype('java/lang/String') }
				else { object_vtype('java/lang/Class') }
			})
		}
		0x15, 0x16, 0x17, 0x18, 0x19 {
			f.push(if op == 0x19 { f.locals[index] } else { vtype(load_kind(op - 0x15)) })
		}
		0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d {
			k :: (op - 0x1a) / 4
			n :: (op - 0x1a) % 4
			f.push(if k == 4 { f.locals[n] } else { vtype(load_kind(k)) })
		}
		0x2e, 0x30, 0x33, 0x34, 0x35 {
			f.pop_n(2)
			f.push(vtype(if op == 0x30 { .float32 } else { .int32 }))
		}
		0x2f, 0x31 {
			f.pop_n(2)
			f.push(vtype(if op == 0x2f { .int64 } else { .float64 }))
		}
		0x32 {
			f.pop_entry()
			array_type :: f.pop_entry()
			if array_type.kind == .object && array_type.name.len > 1 && array_type.name[0] == `[` {
				f.push(desc_vtype(array_type.name.substr(1, int(array_type.name.len), a), a))
			} else {
				f.push(vtype(.null_ref))
			}
		}
		0x36, 0x37, 0x38, 0x39, 0x3a {
			f.set_local(index, f.pop_entry())
		}
		0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e {
			f.set_local((op - 0x3b) % 4, f.pop_entry())
		}
		0x4f, 0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56 {
			f.pop_n(3)
		}
		0x57, 0x59, 0x5a, 0x5b, 0x5c, 0x5d, 0x5e, 0x5f {
			if op == 0x57 {
				f.pop_entry()
			} else {
				form :: dup_form(op, f)
				taken := [4]VType{}
				for i in 0..form.taken_count {
					taken[form.taken_count - 1 - i] = f.pop_entry()
				}
				for i in 0..form.order_len {
					f.push(taken[form.order[i]])
				}
			}
		}
		0x58 {
			if f.peek(0).slot_count() == 2 {
				f.pop_entry()
			} else {
				f.pop_n(2)
			}
		}
		0x60, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x73, 0x78, 0x79, 0x7a, 0x7b, 0x7c, 0x7d, 0x7e, 0x7f, 0x80, 0x81, 0x82, 0x83 {
			f.pop_entry()
		}
		0x74, 0x75, 0x76, 0x77 {}
		0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f, 0x90, 0x91, 0x92, 0x93 {
			f.pop_entry()
			f.push(vtype(match op {
				0x85, 0x8c, 0x8f { .int64 }
				0x86, 0x89, 0x90 { .float32 }
				0x87, 0x8a, 0x8d { .float64 }
				else { .int32 }
			}))
		}
		0x94, 0x95, 0x96, 0x97, 0x98 {
			f.pop_n(2)
			f.push(vtype(.int32))
		}
		0x99, 0x9a, 0x9b, 0x9c, 0x9d, 0x9e, 0xc6, 0xc7, 0xaa, 0xab, 0xac, 0xad, 0xae, 0xaf, 0xb0, 0xbf, 0xb3, 0xc2, 0xc3 {
			f.pop_entry()
		}
		0x9f, 0xa0, 0xa1, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xb5 {
			f.pop_n(2)
		}
		0xb2, 0xb4 {
			if op == 0xb4 {
				f.pop_entry()
			}
			f.push(desc_vtype(t.cls.cp_member(code_u16(code, pc + 1)).desc, a))
		}
		0xb6, 0xb7, 0xb8, 0xb9, 0xba {
			ref :: t.cls.cp_member(code_u16(code, pc + 1))
			md :: parse_method_desc(ref.desc, a)
			f.pop_n(md.params.len)
			if op != 0xb8 && op != 0xba {
				receiver :: f.pop_entry()
				if op == 0xb7 && ref.name == '<init>' && (receiver.kind == .uninit || receiver.kind == .uninit_this) {
					ready :: object_vtype(receiver.name)
					for i in 0..f.locals.len {
						if f.locals[i].is_same(receiver) {
							f.locals[i] = ready
						}
					}
					for i in 0..f.stack.len {
						if f.stack[i].is_same(receiver) {
							f.stack[i] = ready
						}
					}
				}
			}
			if md.ret != 'V' {
				f.push(desc_vtype(md.ret, a))
			}
		}
		0xbb {
			f.push(VType{
				kind:   .uninit
				name:   t.cls.cp_class_name(code_u16(code, pc + 1))
				new_pc: pc
			})
		}
		0xbc {
			f.pop_entry()
			f.push(object_vtype(newarray_desc(int(code[pc + 1]))))
		}
		0xbd {
			f.pop_entry()
			f.push(object_vtype('[${type_desc(t.cls.cp_class_name(code_u16(code, pc + 1)), a)}'@(a)))
		}
		0xbe, 0xc1 {
			f.pop_entry()
			f.push(vtype(.int32))
		}
		0xc0 {
			f.pop_entry()
			f.push(object_vtype(t.cls.cp_class_name(code_u16(code, pc + 1))))
		}
		0xc5 {
			f.pop_n(int(code[pc + 3]))
			f.push(object_vtype(t.cls.cp_class_name(code_u16(code, pc + 1))))
		}
		else {
			return error(t.fail_msg(pc, 'unsupported opcode 0x${u8(op).hex()}'@error))
		}
	}
}

fn newarray_desc(atype int) string {
	return match atype {
		4 { '[Z' }
		5 { '[C' }
		6 { '[F' }
		7 { '[D' }
		8 { '[B' }
		9 { '[S' }
		10 { '[I' }
		else { '[J' }
	}
}

fn field_variant(desc string) int {
	return match desc[0] {
		`J`, `D` { 1 }
		`L`, `[` { 2 }
		`Z` { 3 }
		`B` { 4 }
		`C` { 5 }
		`S` { 6 }
		else { 0 }
	}
}

fn (t &MethodTranslator) emit_return(op int, f &Frame) {
	emitter :: t.emitter
	if (t.method.access & c_acc_synchronized) != 0 {
		emitter.op11x(0x1e, t.sync_reg)
	}
	if op == 0xb1 {
		emitter.op10x(0x0e)
		return
	}
	emitter.return_value(f.peek(0).move_kind(), t.reg(f.slot_of(0)))
}

// translate_insn translates the JVM instruction at `pc` to Dalvik code in frame `f`.
fn (t &MethodTranslator) translate_insn(pc int, f &Frame) ! {
	a :: t.allocator
	emitter :: t.emitter
	pool :: t.conv.pool
	code :: t.code.bytes
	op := int(code[pc])
	index := 0
	is_wide := false
	if op == 0xc4 {
		op = int(code[pc + 1])
		index = code_u16(code, pc + 2)
		is_wide = true
	} else if (op >= 0x15 && op <= 0x19) || (op >= 0x36 && op <= 0x3a) || op == 0x84 {
		index = int(code[pc + 1])
	}
	depth :: f.depth()
	top :: if f.stack.len > 0 { f.slot_of(0) } else { 0 }
	match op {
		0x00, 0x57, 0x58 {}
		0x01 {
			emitter.const32(t.reg(depth), 0)
		}
		0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08 {
			emitter.const32(t.reg(depth), i32(op - 3))
		}
		0x09, 0x0a {
			emitter.const64(t.reg(depth), i64(op - 9))
		}
		0x0b, 0x0c, 0x0d {
			bits :: match op {
				0x0b { u32(0) }
				0x0c { u32(0x3f800000) }
				else { u32(0x40000000) }
			}
			emitter.const32(t.reg(depth), i32(bits))
		}
		0x0e, 0x0f {
			emitter.const64(t.reg(depth), if op == 0x0e { i64(0) } else { i64(0x3ff0000000000000) })
		}
		0x10 {
			emitter.const32(t.reg(depth), i32(i8(code[pc + 1])))
		}
		0x11 {
			emitter.const32(t.reg(depth), i32(code_i16(code, pc + 1)))
		}
		0x12, 0x13, 0x14 {
			e :: t.cls.cp[t.ldc_index(pc)]
			match e.tag {
				c_cp_integer, c_cp_float {
					emitter.const32(t.reg(depth), i32(u32(e.number_bits)))
				}
				c_cp_long, c_cp_double {
					emitter.const64(t.reg(depth), i64(e.number_bits))
				}
				c_cp_string {
					emitter.op21c(0x1a, t.reg(depth), .string_ref, pool.string_id(t.cls.cp_utf8(e.index1)))
				}
				else {
					emitter.op21c(0x1c, t.reg(depth), .type_ref, pool.type_id(type_desc(t.cls.cp_utf8(e.index1), a)))
				}
			}
		}
		0x15, 0x16, 0x17, 0x18, 0x19 {
			emitter.move(vtype(load_kind(op - 0x15)).move_kind(), t.reg(depth), t.local_reg(index))
		}
		0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d {
			emitter.move(vtype(load_kind((op - 0x1a) / 4)).move_kind(), t.reg(depth), t.local_reg((op - 0x1a) % 4))
		}
		0x2e, 0x2f, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35 {
			array_slot :: f.slot_of(1)
			array_type :: f.peek(1)
			dop :: match op {
				0x2e, 0x30 { 0x44 }
				0x2f, 0x31 { 0x45 }
				0x32 { 0x46 }
				0x33 {
					if array_type.name == '[Z' {
						0x47
					} else {
						0x48
					}
				}
				0x34 { 0x49 }
				else { 0x4a }
			}
			emitter.op23x(dop, t.reg(array_slot), t.reg(array_slot), t.reg(top))
		}
		0x36, 0x37, 0x38, 0x39, 0x3a {
			emitter.move(f.peek(0).move_kind(), t.local_reg(index), t.reg(top))
		}
		0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e {
			emitter.move(f.peek(0).move_kind(), t.local_reg((op - 0x3b) % 4), t.reg(top))
		}
		0x4f, 0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56 {
			array_type :: f.peek(2)
			dop :: match op {
				0x4f, 0x51 { 0x4b }
				0x50, 0x52 { 0x4c }
				0x53 { 0x4d }
				0x54 {
					if array_type.name == '[Z' {
						0x4e
					} else {
						0x4f
					}
				}
				0x55 { 0x50 }
				else { 0x51 }
			}
			emitter.op23x(dop, t.reg(top), t.reg(f.slot_of(2)), t.reg(f.slot_of(1)))
		}
		0x59, 0x5a, 0x5b, 0x5c, 0x5d, 0x5e, 0x5f {
			form :: dup_form(op, f)
			base :: depth - f.top_slots(form.taken_count)
			offsets := [4]int{}
			kinds := [4]MoveKind{}
			sizes := [4]int{}
			rel := 0
			for i in 0..form.taken_count {
				entry :: f.peek(form.taken_count - 1 - i)
				offsets[i] = rel
				kinds[i] = entry.move_kind()
				sizes[i] = entry.slot_count()
				rel += sizes[i]
			}
			if op == 0x59 {
				emitter.move(kinds[0], t.reg(depth), t.reg(top))
			} else {
				for i in 0..form.taken_count {
					emitter.move(kinds[i], offsets[i], t.reg(base + offsets[i]))
				}
				at := base
				for j in 0..form.order_len {
					k :: form.order[j]
					emitter.move(kinds[k], t.reg(at), offsets[k])
					at += sizes[k]
				}
			}
		}
		0x60, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x73 {
			bases :: [4]int{0x90, 0x9b, 0xa6, 0xab}
			dop :: bases[(op - 0x60) % 4] + (op - 0x60) / 4
			emitter.op23x(dop, t.reg(f.slot_of(1)), t.reg(f.slot_of(1)), t.reg(top))
		}
		0x78, 0x79, 0x7a, 0x7b, 0x7c, 0x7d, 0x7e, 0x7f, 0x80, 0x81, 0x82, 0x83 {
			dop :: match op {
				0x78 { 0x98 }
				0x79 { 0xa3 }
				0x7a { 0x99 }
				0x7b { 0xa4 }
				0x7c { 0x9a }
				0x7d { 0xa5 }
				0x7e { 0x95 }
				0x7f { 0xa0 }
				0x80 { 0x96 }
				0x81 { 0xa1 }
				0x82 { 0x97 }
				else { 0xa2 }
			}
			emitter.op23x(dop, t.reg(f.slot_of(1)), t.reg(f.slot_of(1)), t.reg(top))
		}
		0x74, 0x75, 0x76, 0x77 {
			negs :: [4]int{0x7b, 0x7d, 0x7f, 0x80}
			kind :: f.peek(0).move_kind()
			emitter.op12x(negs[op - 0x74], t.reg(top), kind, t.reg(top), kind)
		}
		0x84 {
			delta :: if is_wide { code_i16(code, pc + 4) } else { int(i8(code[pc + 2])) }
			local :: t.local_reg(index)
			if local < 256 && fits_i8(delta) {
				emitter.emit(DInsn{
					op:      0xd8
					format:  .f22b
					reg_a:   local
					reg_b:   local
					literal: i64(delta)
				})
			} else {
				emitter.const32(0, i32(delta))
				emitter.move(.single, 1, local)
				emitter.op23x(0x90, 1, 1, 0)
				emitter.move(.single, local, 1)
			}
		}
		0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f, 0x90, 0x91, 0x92, 0x93 {
			dst_kind :: match op {
				0x85, 0x87, 0x8a, 0x8c, 0x8d, 0x8f { MoveKind.wide }
				else { .single }
			}
			emitter.op12x(0x81 + op - 0x85, t.reg(top), dst_kind, t.reg(top), f.peek(0).move_kind())
		}
		0x94, 0x95, 0x96, 0x97, 0x98 {
			dop :: match op {
				0x94 { 0x31 }
				0x95 { 0x2d }
				0x96 { 0x2e }
				0x97 { 0x2f }
				else { 0x30 }
			}
			emitter.op23x(dop, t.reg(f.slot_of(1)), t.reg(f.slot_of(1)), t.reg(top))
		}
		0x99, 0x9a, 0x9b, 0x9c, 0x9d, 0x9e {
			emitter.if_zero(0x38 + op - 0x99, t.reg(top), pc + code_i16(code, pc + 1))
		}
		0xc6, 0xc7 {
			emitter.if_zero(if op == 0xc6 { 0x38 } else { 0x39 }, t.reg(top), pc + code_i16(code, pc + 1))
		}
		0x9f, 0xa0, 0xa1, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6 {
			dop :: if op >= 0xa5 { 0x32 + op - 0xa5 } else { 0x32 + op - 0x9f }
			kind :: f.peek(0).move_kind()
			emitter.if_test(dop, t.reg(f.slot_of(1)), kind, t.reg(top), kind, pc + code_i16(code, pc + 1))
		}
		0xa7 {
			emitter.goto_label(pc + code_i16(code, pc + 1))
		}
		0xc8 {
			emitter.goto_label(pc + code_i32(code, pc + 1))
		}
		0xaa, 0xab {
			base :: switch_base(pc)
			keys := []int{@allocator: a}
			targets := []int{@allocator: a}
			if op == 0xaa {
				low :: code_i32(code, base + 4)
				count :: code_i32(code, base + 8) - low + 1
				keys << low
				for i in 0..count {
					targets << (pc + code_i32(code, base + 12 + 4 * i))
				}
			} else {
				count :: code_i32(code, base + 4)
				for i in 0..count {
					keys << code_i32(code, base + 8 + 8 * i)
					targets << (pc + code_i32(code, base + 12 + 8 * i))
				}
			}
			emitter.switch_table(op == 0xaa, t.reg(top), keys, targets)
			emitter.goto_label(pc + code_i32(code, base))
		}
		0xac, 0xad, 0xae, 0xaf, 0xb0, 0xb1 {
			t.emit_return(op, f)
		}
		0xb2, 0xb3, 0xb4, 0xb5 {
			ref :: t.cls.cp_member(code_u16(code, pc + 1))
			field :: pool.field_id(ref.owner, ref.name, ref.desc)
			variant :: field_variant(ref.desc)
			kind :: desc_move_kind(ref.desc)
			match op {
				0xb2 {
					emitter.emit(DInsn{
						op:       0x60 + variant
						format:   .f21c
						reg_a:    t.reg(depth)
						ref_kind: .field_ref
						pool_id:  field
					})
				}
				0xb3 {
					emitter.emit(DInsn{
						op:       0x67 + variant
						format:   .f21c
						reg_a:    t.reg(top)
						ref_kind: .field_ref
						pool_id:  field
					})
				}
				0xb4 {
					emitter.op22c(0x52 + variant, t.reg(top), kind, true, t.reg(top), .object, .field_ref, field)
				}
				else {
					emitter.op22c(0x59 + variant, t.reg(top), kind, false, t.reg(f.slot_of(1)), .object, .field_ref, field)
				}
			}
		}
		0xb6, 0xb7, 0xb8, 0xb9 {
			t.translate_invoke(op, pc, f)!
		}
		0xba {
			t.translate_indy(pc, f)!
		}
		0xbb {
			emitter.op21c(0x22, t.reg(depth), .type_ref, pool.type_id(type_desc(t.cls.cp_class_name(code_u16(code, pc + 1)), a)))
		}
		0xbc {
			emitter.op22c(0x23, t.reg(top), .object, true, t.reg(top), .single, .type_ref, pool.type_id(newarray_desc(int(code[pc + 1]))))
		}
		0xbd {
			array_desc :: '[${type_desc(t.cls.cp_class_name(code_u16(code, pc + 1)), a)}'@(a)
			emitter.op22c(0x23, t.reg(top), .object, true, t.reg(top), .single, .type_ref, pool.type_id(array_desc))
		}
		0xbe {
			emitter.op12x(0x21, t.reg(top), .single, t.reg(top), .object)
		}
		0xbf {
			emitter.op11x(0x27, t.reg(top))
		}
		0xc0 {
			emitter.op21c(0x1f, t.reg(top), .type_ref, pool.type_id(type_desc(t.cls.cp_class_name(code_u16(code, pc + 1)), a)))
		}
		0xc1 {
			emitter.op22c(0x20, t.reg(top), .single, true, t.reg(top), .object, .type_ref, pool.type_id(type_desc(t.cls.cp_class_name(code_u16(code, pc + 1)), a)))
		}
		0xc2, 0xc3 {
			emitter.op11x(if op == 0xc2 { 0x1d } else { 0x1e }, t.reg(top))
		}
		0xc5 {
			array_desc :: t.cls.cp_class_name(code_u16(code, pc + 1))
			dims :: int(code[pc + 3])
			first :: depth - dims
			if dims == 1 {
				emitter.op22c(0x23, t.reg(first), .object, true, t.reg(first), .single, .type_ref, pool.type_id(array_desc))
			} else {
				emitter.invoke_range(0x25, t.reg(first), dims, pool.type_id('[I'))
				emitter.move_result(.object, t.reg(first + 1))
				component :: array_desc.substr(dims, int(array_desc.len), a)
				emitter.op21c(0x1c, t.reg(first), .type_ref, pool.type_id(component))
				emitter.invoke_range(0x77, t.reg(first), 2, pool.method_id('java/lang/reflect/Array', 'newInstance', '(Ljava/lang/Class;[I)Ljava/lang/Object;'))
				emitter.move_result(.object, t.reg(first))
				emitter.op21c(0x1f, t.reg(first), .type_ref, pool.type_id(array_desc))
			}
		}
		else {
			return error(t.fail_msg(pc, 'unsupported opcode 0x${u8(op).hex()}'@error))
		}
	}
}

fn (t &MethodTranslator) translate_invoke(op int, pc int, f &Frame) ! {
	a :: t.allocator
	ref :: t.cls.cp_member(code_u16(t.code.bytes, pc + 1))
	md :: parse_method_desc(ref.desc, a)
	if ref.owner == 'java/lang/invoke/MethodHandle' && (ref.name == 'invoke' || ref.name == 'invokeExact') {
		return error(t.fail_msg(pc, 'signature polymorphic calls are not supported'))
	}
	arg_slots :: md.param_slots() + if op == 0xb8 { 0 } else { 1 }
	first :: f.depth() - arg_slots
	dop :: match op {
		0xb6 {
			0x74
		}
		0xb7 {
			if ref.name == '<init>' || ref.owner == t.cls.name {
				0x76
			} else {
				0x75
			}
		}
		0xb8 {
			0x77
		}
		else {
			0x78
		}
	}
	t.emitter.invoke_range(dop, t.reg(first), arg_slots, t.conv.pool.method_id(ref.owner, ref.name, ref.desc))
	if md.ret != 'V' {
		t.emitter.move_result(desc_move_kind(md.ret), t.reg(first))
	}
}
