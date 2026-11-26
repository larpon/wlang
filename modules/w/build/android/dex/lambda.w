// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

// `MethodHandle` reference kinds
c_ref_invoke_virtual :: 5 // virtual method
c_ref_invoke_static :: 6 // static method
c_ref_invoke_special :: 7 // private or super method
c_ref_new_invoke_special :: 8 // constructor
c_ref_invoke_interface :: 9 // interface method

c_lmf_serializable :: 1 // `LambdaMetafactory.FLAG_SERIALIZABLE`
c_lmf_markers :: 2 // `LambdaMetafactory.FLAG_MARKERS`
c_lmf_bridges :: 4 // `LambdaMetafactory.FLAG_BRIDGES`

struct LambdaSpec {
	class_name    string
	interfaces    []string
	sam_name      string
	sam_descs     []string // descriptors of functional method and bridges
	capture_descs []string
	impl_kind     int
	impl          MemberRef
	is_interface  bool // `impl` is an interface method
}

// lambda_bodies returns name and descriptor of `c` private methods that are lambda bodies.
fn (conv &Converter) lambda_bodies(c &ClassFile) #[string]int {
	a :: conv.allocator
	bodies := #[string]int{@allocator: a}
	for bsm in c.bootstrap_methods {
		bootstrap :: c.cp_member(c.cp[bsm.handle_index].index2)
		if bootstrap.owner != 'java/lang/invoke/LambdaMetafactory' || bsm.arg_indexes.len < 3 {
			continue
		}
		handle :: c.cp[bsm.arg_indexes[1]]
		impl :: c.cp_member(handle.index2)
		if impl.owner != c.name {
			continue
		}
		for m in c.methods {
			if m.name != impl.name || m.desc != impl.desc || (m.access & c_acc_private) == 0 {
				continue
			}
			key :: '${m.name}${m.desc}'@(a)
			bodies[key] = if (m.access & c_acc_static) != 0 { c_lambda_static } else { c_lambda_receiver }
		}
	}
	return bodies
}

fn (t &MethodTranslator) translate_indy(pc int, f &Frame) ! {
	a :: t.allocator
	c :: t.cls
	entry :: c.cp[code_u16(t.code.bytes, pc + 1)]
	site :: c.cp_member(code_u16(t.code.bytes, pc + 1))
	if entry.index1 >= c.bootstrap_methods.len {
		return error(t.fail_msg(pc, 'bad bootstrap method index'))
	}
	bsm :: c.bootstrap_methods[entry.index1]
	bootstrap :: c.cp_member(c.cp[bsm.handle_index].index2)
	md :: parse_method_desc(site.desc, a)
	if bootstrap.owner == 'java/lang/invoke/StringConcatFactory' && bootstrap.name == 'makeConcatWithConstants' {
		t.translate_concat(f, &md, bsm)
		return
	}
	if bootstrap.owner != 'java/lang/invoke/LambdaMetafactory' || bsm.arg_indexes.len < 3 {
		return error(t.fail_msg(pc, 'unsupported invokedynamic bootstrap ${bootstrap.owner}.${bootstrap.name}'@error))
	}
	handle :: c.cp[bsm.arg_indexes[1]]
	spec := LambdaSpec{
		class_name:    '${c.name}$$ExternalSyntheticLambda${t.conv.lambda_count}'@(a)
		interfaces:    []string{@allocator: a}
		sam_name:      site.name
		sam_descs:     []string{@allocator: a}
		capture_descs: md.params
		impl_kind:     handle.index1
		impl:          c.cp_member(handle.index2)
		is_interface:  c.cp[handle.index2].tag == c_cp_interface_methodref
	}
	t.conv.lambda_count++
	spec.interfaces << internal_name(md.ret, a)
	spec.sam_descs << c.cp_utf8(c.cp[bsm.arg_indexes[0]].index1)
	if bootstrap.name == 'altMetafactory' && bsm.arg_indexes.len > 3 {
		flags :: int(c.cp[bsm.arg_indexes[3]].number_bits)
		at := 4
		if (flags & c_lmf_markers) != 0 {
			count :: int(c.cp[bsm.arg_indexes[at]].number_bits)
			at++
			for _ in 0..count {
				spec.interfaces << c.cp_class_name(bsm.arg_indexes[at])
				at++
			}
		}
		if (flags & c_lmf_bridges) != 0 {
			count :: int(c.cp[bsm.arg_indexes[at]].number_bits)
			at++
			for _ in 0..count {
				spec.sam_descs << c.cp_utf8(c.cp[bsm.arg_indexes[at]].index1)
				at++
			}
		}
		if (flags & c_lmf_serializable) != 0 {
			spec.interfaces << 'java/io/Serializable'
		}
	}
	if spec.impl.owner == c.name {
		key :: '${spec.impl.name}${spec.impl.desc}'@(a)
		if key in t.lambda_kind && t.lambda_kind[key] == c_lambda_receiver {
			spec.impl_kind = c_ref_invoke_static
			spec.impl.desc = '(L${c.name};${spec.impl.desc.substr(1, int(spec.impl.desc.len), a)}'@(a)
		}
	}
	if spec.impl_kind == c_ref_invoke_special {
		return error(t.fail_msg(pc, 'unsupported lambda implementation ${spec.impl.owner}.${spec.impl.name}'@error))
	}
	t.conv.add_lambda_class(&spec)
	// move captured values up one register
	emitter :: t.emitter
	pool :: t.conv.pool
	count :: md.params.len
	cap_slots :: md.param_slots()
	first :: f.depth() - cap_slots
	for i in 0..count {
		entry_slot :: f.slot_of(i)
		emitter.move(f.peek(i).move_kind(), t.reg(entry_slot + 1), t.reg(entry_slot))
	}
	emitter.op21c(0x22, t.reg(first), .type_ref, pool.type_id(type_desc(spec.class_name, a)))
	init_desc :: '(${concat_descs(md.params, a)})V'@(a)
	emitter.invoke_range(0x76, t.reg(first), cap_slots + 1, pool.method_id(spec.class_name, '<init>', init_desc))
}

fn concat_descs(descs []string, a mem.Allocator) string {
	b := strings.new_builder(64, a)
	for d in descs {
		b.write_string(d)
	}
	return b.clone(a)
}

// add_lambda_class adds class that implements the functional interface of `spec`.
fn (conv &Converter) add_lambda_class(spec &LambdaSpec) {
	a :: conv.allocator
	pool :: conv.pool
	dc := DexClass{
		name:        spec.class_name
		access:      c_acc_final | c_acc_synthetic
		super_name:  'java/lang/Object'
		interfaces:  spec.interfaces
		fields:      []DexField{@allocator: a}
		methods:     []DexMethod{@allocator: a}
		annotations: []DexAnnotation{@allocator: a}
	}
	field_ids := []int{@allocator: a}
	for i, capture in spec.capture_descs {
		name :: 'f$${i}'@(a)
		dc.fields << DexField{
			name:        name
			desc:        capture
			access:      c_acc_private | c_acc_final | c_acc_synthetic
			annotations: []DexAnnotation{@allocator: a}
		}
		field_ids << pool.field_id(spec.class_name, name, capture)
	}
	// constructor
	cap_slots := 0
	for capture in spec.capture_descs {
		cap_slots += desc_slot_count(capture)
	}
	init := new_asm(0, a)
	this_reg :: c_scratch_regs
	init.invoke_range(0x76, this_reg, 1, pool.method_id('java/lang/Object', '<init>', '()V'))
	at := this_reg + 1
	for i, capture in spec.capture_descs {
		init.op22c(0x59 + field_variant(capture), at, desc_move_kind(capture), false, this_reg, .object, .field_ref, field_ids[i])
		at += desc_slot_count(capture)
	}
	init.op10x(0x0e)
	dc.methods << DexMethod{
		name:              '<init>'
		desc:              '(${concat_descs(spec.capture_descs, a)})V'@(a)
		access:            c_acc_public | c_acc_synthetic | c_acc_constructor
		emitter:           init
		registers:         c_scratch_regs + 1 + cap_slots
		ins:               1 + cap_slots
		param_count:       spec.capture_descs.len
		annotations:       []DexAnnotation{@allocator: a}
		param_annotations: [][]DexAnnotation{@allocator: a}
	}
	for sam_desc in spec.sam_descs {
		is_known := false
		for m in dc.methods {
			if m.name == spec.sam_name && m.desc == sam_desc {
				is_known = true
			}
		}
		if !is_known {
			dc.methods << conv.lambda_method(spec, sam_desc, field_ids)
		}
	}
	conv.classes << dc
}

// lambda_method returns the functional method `sam_desc` of the lambda class of `spec`.
fn (conv &Converter) lambda_method(spec &LambdaSpec, sam_desc string, field_ids []int) DexMethod {
	a :: conv.allocator
	pool :: conv.pool
	sam :: parse_method_desc(sam_desc, a)
	impl_md :: parse_method_desc(spec.impl.desc, a)
	impl_params := []string{@allocator: a}
	if spec.impl_kind == c_ref_invoke_virtual || spec.impl_kind == c_ref_invoke_interface {
		impl_params << type_desc(spec.impl.owner, a)
	}
	for p in impl_md.params {
		impl_params << p
	}
	is_new :: spec.impl_kind == c_ref_new_invoke_special
	arg_slots := 0
	for p in impl_params {
		arg_slots += desc_slot_count(p)
	}
	work :: arg_slots + 3
	ins :: 1 + sam.param_slots()
	registers :: c_scratch_regs + work + ins
	this_reg :: registers - ins
	base :: c_scratch_regs
	arg_base :: if is_new { base + 1 } else { base }
	emitter := new_asm(0, a)
	at := arg_base
	param_reg := this_reg + 1
	for k, p in impl_params {
		if k < spec.capture_descs.len {
			emitter.op22c(0x52 + field_variant(p), at, desc_move_kind(p), true, this_reg, .object, .field_ref, field_ids[k])
		} else {
			src :: sam.params[k - spec.capture_descs.len]
			conv.adapt(emitter, src, param_reg, p, at)
			param_reg += desc_slot_count(src)
		}
		at += desc_slot_count(p)
	}
	method :: pool.method_id(spec.impl.owner, spec.impl.name, spec.impl.desc)
	result_desc := impl_md.ret
	if is_new {
		emitter.op21c(0x22, base, .type_ref, pool.type_id(type_desc(spec.impl.owner, a)))
		emitter.invoke_range(0x76, base, arg_slots + 1, method)
		result_desc = type_desc(spec.impl.owner, a)
	} else {
		op :: match spec.impl_kind {
			c_ref_invoke_static { 0x77 }
			c_ref_invoke_interface { 0x78 }
			else {
				if spec.is_interface {
					0x78
				} else {
					0x74
				}
			}
		}
		emitter.invoke_range(op, arg_base, arg_slots, method)
		if result_desc != 'V' {
			emitter.move_result(desc_move_kind(result_desc), base)
		}
	}
	if sam.ret == 'V' {
		emitter.op10x(0x0e)
	} else {
		conv.adapt(emitter, result_desc, base, sam.ret, base)
		emitter.return_value(desc_move_kind(sam.ret), base)
	}
	return DexMethod{
		name:              spec.sam_name
		desc:              sam_desc
		access:            c_acc_public | c_acc_final | c_acc_synthetic
		emitter:           emitter
		registers:         registers
		ins:               ins
		param_count:       sam.params.len
		annotations:       []DexAnnotation{@allocator: a}
		param_annotations: [][]DexAnnotation{@allocator: a}
	}
}

fn is_primitive_desc(desc string) bool {
	return desc[0] != `L` && desc[0] != `[`
}

fn box_class(desc string) string {
	return match desc[0] {
		`Z` { 'java/lang/Boolean' }
		`B` { 'java/lang/Byte' }
		`C` { 'java/lang/Character' }
		`S` { 'java/lang/Short' }
		`J` { 'java/lang/Long' }
		`F` { 'java/lang/Float' }
		`D` { 'java/lang/Double' }
		else { 'java/lang/Integer' }
	}
}

fn unbox_method(desc string) string {
	return match desc[0] {
		`Z` { 'booleanValue' }
		`B` { 'byteValue' }
		`C` { 'charValue' }
		`S` { 'shortValue' }
		`J` { 'longValue' }
		`F` { 'floatValue' }
		`D` { 'doubleValue' }
		else { 'intValue' }
	}
}

// widen_op returns the Dalvik conversion opcode of `src` to `dst`, or `0`.
fn widen_op(src u8, dst u8) int {
	if src == dst || (dst != `J` && dst != `F` && dst != `D`) {
		return 0
	}
	if src == `J` {
		return if dst == `F` { 0x85 } else { 0x86 }
	}
	if src == `F` {
		return 0x89
	}
	return match dst {
		`J` { 0x81 }
		`F` { 0x82 }
		else { 0x83 }
	}
}

fn (conv &Converter) adapt(emitter &Asm, src_desc string, src int, dst_desc string, dst int) {
	a :: conv.allocator
	pool :: conv.pool
	src_prim :: is_primitive_desc(src_desc)
	dst_prim :: is_primitive_desc(dst_desc)
	if !src_prim && !dst_prim {
		emitter.move(.object, dst, src)
		if dst_desc != src_desc && dst_desc != 'Ljava/lang/Object;' {
			emitter.op21c(0x1f, dst, .type_ref, pool.type_id(dst_desc))
		}
	} else if !src_prim && dst_prim {
		box :: box_class(dst_desc)
		emitter.move(.object, dst, src)
		emitter.op21c(0x1f, dst, .type_ref, pool.type_id(type_desc(box, a)))
		emitter.invoke_range(0x74, dst, 1, pool.method_id(box, unbox_method(dst_desc), '()${dst_desc}'@(a)))
		emitter.move_result(desc_move_kind(dst_desc), dst)
	} else if src_prim && !dst_prim {
		box :: box_class(src_desc)
		emitter.move(desc_move_kind(src_desc), dst, src)
		emitter.invoke_range(0x77, dst, desc_slot_count(src_desc), pool.method_id(box, 'valueOf', '(${src_desc})L${box};'@(a)))
		emitter.move_result(.object, dst)
	} else {
		emitter.move(desc_move_kind(src_desc), dst, src)
		op :: widen_op(src_desc[0], dst_desc[0])
		if op != 0 {
			emitter.op12x(op, dst, desc_move_kind(dst_desc), dst, desc_move_kind(src_desc))
		}
	}
}

fn append_desc(desc string) string {
	return match desc[0] {
		`Z` { 'Z' }
		`C` { 'C' }
		`B`, `S`, `I` { 'I' }
		`J` { 'J' }
		`F` { 'F' }
		`D` { 'D' }
		else {
			if desc == 'Ljava/lang/String;' {
				desc
			} else {
				'Ljava/lang/Object;'
			}
		}
	}
}

fn (t &MethodTranslator) translate_concat(f &Frame, md &MethodDesc, bsm BootstrapMethod) {
	a :: t.allocator
	c :: t.cls
	emitter :: t.emitter
	pool :: t.conv.pool
	recipe :: c.cp_utf8(c.cp[bsm.arg_indexes[0]].index1)
	depth :: f.depth()
	first :: depth - md.param_slots()
	builder :: t.reg(depth)
	value :: t.reg(depth + 1)
	emitter.op21c(0x22, builder, .type_ref, pool.type_id('Ljava/lang/StringBuilder;'))
	emitter.invoke_range(0x76, builder, 1, pool.method_id('java/lang/StringBuilder', '<init>', '()V'))
	literal := strings.new_builder(64, a)
	arg := 0
	arg_slot := first
	constant := 1
	for i := 0; i <= recipe.len; i++ {
		ch :: if i < recipe.len { recipe[i] } else { u8(1) }
		if ch == u8(2) {
			e :: c.cp[bsm.arg_indexes[constant]]
			constant++
			if e.tag == c_cp_string {
				literal.write_string(c.cp_utf8(e.index1))
			} else {
				literal.write_string('${i32(u32(e.number_bits))}'@(a))
			}
			continue
		}
		if ch != u8(1) {
			literal.write_byte(ch)
			continue
		}
		if literal.str_view().len > 0 {
			emitter.op21c(0x1a, value, .string_ref, pool.string_id(literal.clone(a)))
			emitter.invoke_range(0x74, builder, 2, pool.method_id('java/lang/StringBuilder', 'append', '(Ljava/lang/String;)Ljava/lang/StringBuilder;'))
			literal.clear()
		}
		if i == recipe.len {
			break
		}
		desc :: md.params[arg]
		emitter.move(desc_move_kind(desc), value, t.reg(arg_slot))
		emitter.invoke_range(0x74, builder, 1 + desc_slot_count(desc), pool.method_id('java/lang/StringBuilder', 'append', '(${append_desc(desc)})Ljava/lang/StringBuilder;'@(a)))
		arg_slot += desc_slot_count(desc)
		arg++
	}
	emitter.invoke_range(0x74, builder, 1, pool.method_id('java/lang/StringBuilder', 'toString', '()Ljava/lang/String;'))
	emitter.move_result(.object, t.reg(first))
}
