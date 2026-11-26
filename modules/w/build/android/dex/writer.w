// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import encoding.binary
$import crypto.sha1
$import hash.adler32

c_header_size :: 0x70 // dex header
c_no_index :: u32(0xffffffff) // `NO_INDEX`

fn signed_size(v i64) int {
	for n in 1..8 {
		bits :: u64(8 * n)
		low :: i64(-1) << (bits - 1)
		if v >= low && v < -low {
			return n
		}
	}
	return 8
}

fn unsigned_size(v u64) int {
	n := 1
	for n < 8 && (v >> u64(8 * n)) != 0 {
		n++
	}
	return n
}

fn put_value_bytes(w &binary.Writer, kind u8, value u64, n int) {
	w.write_u8(u8((int(n - 1) << 5) | int(kind)))
	for k in 0..n {
		w.write_u8(u8((value >> u64(8 * k)) & 0xff))
	}
}

struct SectionInfo {
	kind   int
	count  int
	offset int
}

struct AnnotationSetPlan {
	annotations []DexAnnotation
	item_offs   []int
	offset      int
}

struct MemberSet {
	index int // final field or method index
	set   int
}

struct DirectoryPlan {
	class_set  int
	fields     []MemberSet
	methods    []MemberSet
	parameters []MemberSet
	offset     int
}

struct DexWriter {
	conv        &Converter
	pool        &Pool
	out         binary.Writer
	sections    []SectionInfo
	class_order []int // supertypes first
	allocator   mem.Allocator
}

fn (dw &DexWriter) intern_value(v &EValue) {
	pool :: dw.pool
	match v.kind {
		c_value_string {
			pool.string_id(v.text)
		}
		c_value_type {
			pool.type_id(v.text)
		}
		c_value_field, c_value_enum {
			pool.field_id(v.member_owner, v.member_name, v.member_desc)
		}
		c_value_method {
			pool.method_id(v.member_owner, v.member_name, v.member_desc)
		}
		c_value_array {
			for i in 0..v.values.len {
				dw.intern_value(&v.values[i])
			}
		}
		c_value_annotation {
			for i in 0..v.annotations.len {
				dw.intern_annotation(&v.annotations[i])
			}
		}
		else {}
	}
}

fn (dw &DexWriter) intern_annotation(an &DexAnnotation) {
	dw.pool.type_id(an.type_desc)
	for name in an.names {
		dw.pool.string_id(name)
	}
	for i in 0..an.values.len {
		dw.intern_value(&an.values[i])
	}
}

fn (dw &DexWriter) intern_annotations(list []DexAnnotation) {
	for i in 0..list.len {
		dw.intern_annotation(&list[i])
	}
}

fn (dw &DexWriter) intern_classes() {
	a :: dw.allocator
	pool :: dw.pool
	for c in dw.conv.classes {
		pool.type_id(type_desc(c.name, a))
		if c.super_name != '' {
			pool.type_id(type_desc(c.super_name, a))
		}
		for i in c.interfaces {
			pool.type_id(type_desc(i, a))
		}
		if c.source_file != '' {
			pool.string_id(c.source_file)
		}
		dw.intern_annotations(c.annotations)
		for f in c.fields {
			pool.field_id(c.name, f.name, f.desc)
			dw.intern_annotations(f.annotations)
			if f.has_value {
				dw.intern_value(&f.value)
			}
		}
		for m in c.methods {
			pool.method_id(c.name, m.name, m.desc)
			dw.intern_annotations(m.annotations)
			for list in m.param_annotations {
				dw.intern_annotations(list)
			}
		}
	}
}

fn (dw &DexWriter) sort_classes() ! {
	a :: dw.allocator
	classes :: dw.conv.classes
	by_name := #[string]int{@allocator: a}
	for i, c in classes {
		if c.name in by_name {
			return error('class ${c.name} is defined twice'@error)
		}
		by_name[c.name] = i
	}
	state := []int{len: classes.len, @allocator: a}
	dw.class_order = []int{@allocator: a}
	stack := []int{@allocator: a}
	for root in 0..classes.len {
		if state[root] != 0 {
			continue
		}
		stack << root
		for stack.len > 0 {
			i :: stack[stack.len - 1]
			if state[i] == 0 {
				state[i] = 1
				c :: classes[i]
				if c.super_name in by_name && state[by_name[c.super_name]] == 0 {
					stack << by_name[c.super_name]
				}
				for name in c.interfaces {
					if name in by_name && state[by_name[name]] == 0 {
						stack << by_name[name]
					}
				}
				continue
			}
			stack.delete(stack.len - 1)
			if state[i] == 1 {
				state[i] = 2
				dw.class_order << i
			}
		}
	}
}

fn (dw &DexWriter) section(kind int, count int, offset int) {
	if count > 0 {
		dw.sections << SectionInfo{
			kind:   kind
			count:  count
			offset: offset
		}
	}
}

fn (dw &DexWriter) put_value(v &EValue) {
	w :: &dw.out
	pool :: dw.pool
	match v.kind {
		c_value_byte, c_value_short, c_value_int {
			value :: i64(i32(u32(v.bits)))
			put_value_bytes(w, v.kind, u64(value), signed_size(value))
		}
		c_value_long {
			value :: i64(v.bits)
			put_value_bytes(w, v.kind, u64(value), signed_size(value))
		}
		c_value_char {
			value :: v.bits & 0xffff
			put_value_bytes(w, v.kind, value, unsigned_size(value))
		}
		c_value_float {
			put_value_bytes(w, v.kind, v.bits & 0xffffffff, 4)
		}
		c_value_double {
			put_value_bytes(w, v.kind, v.bits, 8)
		}
		c_value_string, c_value_type, c_value_field, c_value_enum, c_value_method {
			index :: match v.kind {
				c_value_string { pool.string_index[pool.string_id(v.text)] }
				c_value_type { pool.type_index[pool.type_id(v.text)] }
				c_value_method { pool.method_index[pool.method_id(v.member_owner, v.member_name, v.member_desc)] }
				else { pool.field_index[pool.field_id(v.member_owner, v.member_name, v.member_desc)] }
			}
			put_value_bytes(w, v.kind, u64(index), unsigned_size(u64(index)))
		}
		c_value_array {
			w.write_u8(u8(c_value_array))
			w.write_uleb128(u64(v.values.len))
			for i in 0..v.values.len {
				dw.put_value(&v.values[i])
			}
		}
		c_value_annotation {
			w.write_u8(u8(c_value_annotation))
			dw.put_encoded_annotation(&v.annotations[0])
		}
		c_value_boolean {
			w.write_u8(u8((int(v.bits & 1) << 5) | int(c_value_boolean)))
		}
		else {
			w.write_u8(u8(c_value_null))
		}
	}
}

fn (dw &DexWriter) put_encoded_annotation(an &DexAnnotation) {
	pool :: dw.pool
	dw.out.write_uleb128(u64(pool.type_index[pool.type_id(an.type_desc)]))
	dw.out.write_uleb128(u64(an.names.len))
	// elements sorted by name index
	order := []int{@allocator: dw.allocator}
	for i in 0..an.names.len {
		order << i
		j := order.len - 1
		for j > 0 && pool.string_index[pool.string_id(an.names[order[j - 1]])] > pool.string_index[pool.string_id(an.names[order[j]])] {
			tmp :: order[j]
			order[j] = order[j - 1]
			order[j - 1] = tmp
			j--
		}
	}
	for i in order {
		dw.out.write_uleb128(u64(pool.string_index[pool.string_id(an.names[i])]))
		dw.put_value(&an.values[i])
	}
}

// add_set_plan adds an annotation set plan of `list` sorted by type index and returns its index, or `-1`.
fn (dw &DexWriter) add_set_plan(plans &[]AnnotationSetPlan, list []DexAnnotation) int {
	if list.len == 0 {
		return -1
	}
	pool :: dw.pool
	sorted := []DexAnnotation{@allocator: dw.allocator}
	for an in list {
		sorted << an
		j := sorted.len - 1
		for j > 0 && pool.type_index[pool.type_id(sorted[j - 1].type_desc)] > pool.type_index[pool.type_id(sorted[j].type_desc)] {
			tmp :: sorted[j]
			sorted[j] = sorted[j - 1]
			sorted[j - 1] = tmp
			j--
		}
	}
	plans << AnnotationSetPlan{
		annotations: sorted
		item_offs:   []int{@allocator: dw.allocator}
	}
	return plans.len - 1
}

fn sort_member_sets(list &[]MemberSet) {
	for i in 1..list.len {
		j := i
		for j > 0 && list[j - 1].index > list[j].index {
			tmp :: list[j]
			list[j] = list[j - 1]
			list[j - 1] = tmp
			j--
		}
	}
}

fn (dw &DexWriter) put_debug_info(m &DexMethod) {
	emitter :: m.emitter
	w :: &dw.out
	// positions sorted by address
	lines := []LabelLine{@allocator: dw.allocator}
	for entry in emitter.lines {
		lines << entry
		j := lines.len - 1
		for j > 0 && emitter.label_address(lines[j - 1].label) > emitter.label_address(lines[j].label) {
			tmp :: lines[j]
			lines[j] = lines[j - 1]
			lines[j - 1] = tmp
			j--
		}
	}
	line := lines[0].line
	w.write_uleb128(u64(line))
	w.write_uleb128(u64(m.param_count))
	for _ in 0..m.param_count {
		w.write_uleb128(0)
	}
	addr := 0
	for entry in lines {
		entry_addr :: emitter.label_address(entry.label)
		line_delta := entry.line - line
		addr_delta := entry_addr - addr
		if line_delta < -4 || line_delta > 10 {
			w.write_u8(0x02)
			w.write_sleb128(i64(line_delta))
			line_delta = 0
		}
		if (line_delta + 4) + addr_delta * 15 + 0x0a > 255 {
			w.write_u8(0x01)
			w.write_uleb128(u64(addr_delta))
			addr_delta = 0
		}
		w.write_u8(u8((line_delta + 4) + addr_delta * 15 + 0x0a))
		line = entry.line
		addr = entry_addr
	}
	w.write_u8(0x00)
}

fn (dw &DexWriter) put_code_item(m &DexMethod) ! {
	emitter :: m.emitter
	w :: &dw.out
	pool :: dw.pool
	a :: dw.allocator
	handlers := binary.Writer{
		data: []u8{@allocator: a}
	}
	try_count := 0
	try_bytes := binary.Writer{
		data: []u8{@allocator: a}
	}
	handlers.write_uleb128(u64(emitter.tries.len))
	for tr in emitter.tries {
		start :: emitter.label_address(tr.start_label)
		end :: emitter.label_address(tr.end_label)
		if end <= start {
			continue
		}
		if end - start > 0xffff {
			return error('try range of ${end - start} code units is too large'@error)
		}
		try_bytes.write_u32(u32(start))
		try_bytes.write_u16(u16(end - start))
		try_bytes.write_u16(u16(handlers.data.len))
		try_count++
		typed := 0
		catch_all := -1
		for h in tr.handlers {
			if h.type_id == -1 {
				catch_all = emitter.label_address(h.label)
			} else {
				typed++
			}
		}
		handlers.write_sleb128(i64(if catch_all >= 0 { -typed } else { typed }))
		for h in tr.handlers {
			if h.type_id != -1 {
				handlers.write_uleb128(u64(pool.type_index[h.type_id]))
				handlers.write_uleb128(u64(emitter.label_address(h.label)))
			}
		}
		if catch_all >= 0 {
			handlers.write_uleb128(u64(catch_all))
		}
	}
	if try_count != emitter.tries.len {
		// rewrite the list size if empty ranges were left out
		fixed := binary.Writer{
			data: []u8{@allocator: a}
		}
		fixed.write_uleb128(u64(try_count))
		old := binary.Writer{
			data: []u8{@allocator: a}
		}
		old.write_uleb128(u64(emitter.tries.len))
		delta :: fixed.data.len - old.data.len
		for k in 0..try_count {
			at :: k * 8 + 6
			value :: int(try_bytes.data[at]) | (int(try_bytes.data[at + 1]) << 8)
			binary.write_le_u16(&try_bytes.data, at, u16(value + delta))
		}
		for k in old.data.len..handlers.data.len {
			fixed.data << handlers.data[k]
		}
		handlers = fixed
	}
	w.write_u16(u16(m.registers))
	w.write_u16(u16(m.ins))
	w.write_u16(u16(emitter.outs))
	w.write_u16(u16(try_count))
	w.write_u32(u32(m.debug_off))
	w.write_u32(u32(m.code_units.len))
	for unit in m.code_units {
		w.write_u16(u16(unit))
	}
	if try_count > 0 {
		if m.code_units.len % 2 == 1 {
			w.write_u16(0)
		}
		for b in try_bytes.data {
			w.data << b
		}
		for b in handlers.data {
			w.data << b
		}
	}
}

fn put_field_list(w &binary.Writer, list []MemberSet, c &DexClass) {
	prev := 0
	for e in list {
		w.write_uleb128(u64(e.index - prev))
		w.write_uleb128(u64(c.fields[e.set].access))
		prev = e.index
	}
}

fn put_method_list(w &binary.Writer, list []MemberSet, c &DexClass) {
	prev := 0
	for e in list {
		m :: c.methods[e.set]
		w.write_uleb128(u64(e.index - prev))
		w.write_uleb128(u64(m.access))
		w.write_uleb128(u64(if m.emitter != nil { m.code_off } else { 0 }))
		prev = e.index
	}
}

fn default_value(desc string) EValue {
	kind :: match desc[0] {
		`Z` { c_value_boolean }
		`B` { c_value_byte }
		`S` { c_value_short }
		`C` { c_value_char }
		`I` { c_value_int }
		`J` { c_value_long }
		`F` { c_value_float }
		`D` { c_value_double }
		else { c_value_null }
	}
	return EValue{
		kind: kind
	}
}

fn is_direct(access int) bool {
	return (access & (c_acc_static | c_acc_private | c_acc_constructor)) != 0
}

fn write_dex(conv &Converter) ![]u8 {
	a :: conv.allocator
	dw := DexWriter{
		conv:      conv
		pool:      conv.pool
		out:       binary.Writer{
			data: []u8{cap: 64 * 1024, @allocator: a}
		}
		sections:  []SectionInfo{@allocator: a}
		allocator: a
	}
	pool :: conv.pool
	dw.intern_classes()
	dw.sort_classes()!
	pool.sort()
	if pool.methods.len > 65536 {
		return error('${pool.methods.len} method references do not fit one dex file (multidex is not supported)'@error)
	}
	if pool.fields.len > 65536 {
		return error('${pool.fields.len} field references do not fit one dex file (multidex is not supported)'@error)
	}
	if pool.types.len > 65536 || pool.protos.len > 65536 {
		return error('too many types or prototypes for one dex file')
	}
	classes :: conv.classes
	w :: &dw.out
	string_ids_off :: c_header_size
	type_ids_off :: string_ids_off + 4 * pool.strings.len
	proto_ids_off :: type_ids_off + 4 * pool.types.len
	field_ids_off :: proto_ids_off + 12 * pool.protos.len
	method_ids_off :: field_ids_off + 8 * pool.fields.len
	class_defs_off :: method_ids_off + 8 * pool.methods.len
	data_off :: class_defs_off + 32 * classes.len
	for _ in 0..data_off {
		w.data << u8(0)
	}
	// encode code first, debug info and try items need the addresses
	for ci in 0..classes.len {
		for mi in 0..classes[ci].methods.len {
			m := &classes[ci].methods[mi]
			if m.emitter != nil {
				m.emitter.layout(pool)
				m.code_units = []u16{cap: 64, @allocator: a}
				m.emitter.encode(pool, &m.code_units)!
			}
		}
	}
	// type lists
	type_lists := #[string]int{@allocator: a}
	type_list_start :: w.data.len
	type_list_count := 0
	proto_params_off := []int{len: pool.protos.len, @allocator: a}
	for pid in pool.proto_order {
		proto :: pool.protos[pid]
		if proto.param_type_ids.len == 0 {
			continue
		}
		key := strings.new_builder(32, a)
		for t in proto.param_type_ids {
			key.write_int(pool.type_index[t])
			key.write_byte(`,`)
		}
		key_text :: key.clone(a)
		if key_text !in type_lists {
			w.align(4)
			type_lists[key_text] = w.data.len
			type_list_count++
			w.write_u32(u32(proto.param_type_ids.len))
			for t in proto.param_type_ids {
				w.write_u16(u16(pool.type_index[t]))
			}
		}
		proto_params_off[pid] = type_lists[key_text]
	}
	interfaces_off := []int{len: classes.len, @allocator: a}
	for ci in 0..classes.len {
		c :: classes[ci]
		if c.interfaces.len == 0 {
			continue
		}
		key := strings.new_builder(32, a)
		for name in c.interfaces {
			key.write_int(pool.type_index[pool.type_id(type_desc(name, a))])
			key.write_byte(`,`)
		}
		key_text :: key.clone(a)
		if key_text !in type_lists {
			w.align(4)
			type_lists[key_text] = w.data.len
			type_list_count++
			w.write_u32(u32(c.interfaces.len))
			for name in c.interfaces {
				w.write_u16(u16(pool.type_index[pool.type_id(type_desc(name, a))]))
			}
		}
		interfaces_off[ci] = type_lists[key_text]
	}
	dw.section(0x1001, type_list_count, type_list_start)
	// annotation plans
	plans := []AnnotationSetPlan{@allocator: a}
	ref_lists := [][]int{@allocator: a}
	dirs := []DirectoryPlan{@allocator: a}
	dir_of_class := []int{len: classes.len, init: -1, @allocator: a}
	for ci in 0..classes.len {
		c :: classes[ci]
		dir := DirectoryPlan{
			class_set:  dw.add_set_plan(&plans, c.annotations)
			fields:     []MemberSet{@allocator: a}
			methods:    []MemberSet{@allocator: a}
			parameters: []MemberSet{@allocator: a}
		}
		for f in c.fields {
			set :: dw.add_set_plan(&plans, f.annotations)
			if set >= 0 {
				dir.fields << MemberSet{
					index: pool.field_index[pool.field_id(c.name, f.name, f.desc)]
					set:   set
				}
			}
		}
		for m in c.methods {
			index :: pool.method_index[pool.method_id(c.name, m.name, m.desc)]
			set :: dw.add_set_plan(&plans, m.annotations)
			if set >= 0 {
				dir.methods << MemberSet{
					index: index
					set:   set
				}
			}
			has_param_annotations := false
			for list in m.param_annotations {
				if list.len > 0 {
					has_param_annotations = true
				}
			}
			if has_param_annotations {
				ref_list := []int{@allocator: a}
				for list in m.param_annotations {
					ref_list << dw.add_set_plan(&plans, list)
				}
				ref_lists << ref_list
				dir.parameters << MemberSet{
					index: index
					set:   ref_lists.len - 1
				}
			}
		}
		if dir.class_set >= 0 || dir.fields.len > 0 || dir.methods.len > 0 || dir.parameters.len > 0 {
			sort_member_sets(&dir.fields)
			sort_member_sets(&dir.methods)
			sort_member_sets(&dir.parameters)
			dirs << dir
			dir_of_class[ci] = dirs.len - 1
		}
	}
	annotation_start :: w.data.len
	annotation_count := 0
	for pi in 0..plans.len {
		for an in plans[pi].annotations {
			plans[pi].item_offs << w.data.len
			w.write_u8(u8(an.visibility))
			dw.put_encoded_annotation(&an)
			annotation_count++
		}
	}
	dw.section(0x2004, annotation_count, annotation_start)
	w.align(4)
	set_start :: w.data.len
	for pi in 0..plans.len {
		plans[pi].offset = w.data.len
		w.write_u32(u32(plans[pi].item_offs.len))
		for off in plans[pi].item_offs {
			w.write_u32(u32(off))
		}
	}
	dw.section(0x1003, plans.len, set_start)
	ref_list_start :: w.data.len
	ref_list_offs := []int{@allocator: a}
	for list in ref_lists {
		ref_list_offs << w.data.len
		w.write_u32(u32(list.len))
		for set in list {
			w.write_u32(if set < 0 { u32(0) } else { u32(plans[set].offset) })
		}
	}
	dw.section(0x1002, ref_lists.len, ref_list_start)
	dir_start :: w.data.len
	for di in 0..dirs.len {
		dir :: dirs[di]
		dirs[di].offset = w.data.len
		w.write_u32(if dir.class_set < 0 { u32(0) } else { u32(plans[dir.class_set].offset) })
		w.write_u32(u32(dir.fields.len))
		w.write_u32(u32(dir.methods.len))
		w.write_u32(u32(dir.parameters.len))
		for e in dir.fields {
			w.write_u32(u32(e.index))
			w.write_u32(u32(plans[e.set].offset))
		}
		for e in dir.methods {
			w.write_u32(u32(e.index))
			w.write_u32(u32(plans[e.set].offset))
		}
		for e in dir.parameters {
			w.write_u32(u32(e.index))
			w.write_u32(u32(ref_list_offs[e.set]))
		}
	}
	dw.section(0x2006, dirs.len, dir_start)
	// debug info
	debug_start :: w.data.len
	debug_count := 0
	for ci in 0..classes.len {
		for mi in 0..classes[ci].methods.len {
			m := &classes[ci].methods[mi]
			if m.emitter != nil && m.emitter.lines.len > 0 {
				m.debug_off = w.data.len
				dw.put_debug_info(m)
				debug_count++
			}
		}
	}
	dw.section(0x2003, debug_count, debug_start)
	// code items
	w.align(4)
	code_start :: w.data.len
	code_count := 0
	for ci in 0..classes.len {
		for mi in 0..classes[ci].methods.len {
			m := &classes[ci].methods[mi]
			if m.emitter != nil {
				w.align(4)
				m.code_off = w.data.len
				dw.put_code_item(m)!
				code_count++
			}
		}
	}
	dw.section(0x2001, code_count, code_start)
	// class data
	class_data_start :: w.data.len
	class_data_off := []int{len: classes.len, @allocator: a}
	class_data_count := 0
	for ci in 0..classes.len {
		c :: classes[ci]
		if c.fields.len == 0 && c.methods.len == 0 {
			continue
		}
		static_fields := []MemberSet{@allocator: a}
		instance_fields := []MemberSet{@allocator: a}
		for fi, f in c.fields {
			e :: MemberSet{
				index: pool.field_index[pool.field_id(c.name, f.name, f.desc)]
				set:   fi
			}
			if (f.access & c_acc_static) != 0 {
				static_fields << e
			} else {
				instance_fields << e
			}
		}
		direct_methods := []MemberSet{@allocator: a}
		virtual_methods := []MemberSet{@allocator: a}
		for mi, m in c.methods {
			e :: MemberSet{
				index: pool.method_index[pool.method_id(c.name, m.name, m.desc)]
				set:   mi
			}
			if is_direct(m.access) {
				direct_methods << e
			} else {
				virtual_methods << e
			}
		}
		sort_member_sets(&static_fields)
		sort_member_sets(&instance_fields)
		sort_member_sets(&direct_methods)
		sort_member_sets(&virtual_methods)
		class_data_off[ci] = w.data.len
		class_data_count++
		w.write_uleb128(u64(static_fields.len))
		w.write_uleb128(u64(instance_fields.len))
		w.write_uleb128(u64(direct_methods.len))
		w.write_uleb128(u64(virtual_methods.len))
		put_field_list(w, static_fields, &c)
		put_field_list(w, instance_fields, &c)
		put_method_list(w, direct_methods, &c)
		put_method_list(w, virtual_methods, &c)
		static_fields.free()
		instance_fields.free()
		direct_methods.free()
		virtual_methods.free()
	}
	dw.section(0x2000, class_data_count, class_data_start)
	// string data
	string_data_start :: w.data.len
	string_data_off := []int{len: pool.strings.len, @allocator: a}
	for id in pool.string_order {
		text :: pool.strings[id]
		string_data_off[id] = w.data.len
		w.write_uleb128(u64(utf16_length(text)))
		for i in 0..text.len {
			w.data << text[i]
		}
		w.data << u8(0)
	}
	dw.section(0x2002, pool.strings.len, string_data_start)
	// static values
	array_start :: w.data.len
	array_count := 0
	static_values_off := []int{len: classes.len, @allocator: a}
	for ci in 0..classes.len {
		c :: classes[ci]
		statics := []MemberSet{@allocator: a}
		for fi, f in c.fields {
			if (f.access & c_acc_static) != 0 {
				statics << MemberSet{
					index: pool.field_index[pool.field_id(c.name, f.name, f.desc)]
					set:   fi
				}
			}
		}
		sort_member_sets(&statics)
		last := -1
		for k, e in statics {
			if c.fields[e.set].has_value {
				last = k
			}
		}
		if last < 0 {
			continue
		}
		static_values_off[ci] = w.data.len
		array_count++
		w.write_uleb128(u64(last + 1))
		for k in 0..last + 1 {
			f :: c.fields[statics[k].set]
			value :: if f.has_value { f.value } else { default_value(f.desc) }
			dw.put_value(&value)
		}
	}
	dw.section(0x2005, array_count, array_start)
	// map list
	w.align(4)
	map_off :: w.data.len
	dw.section(0x1000, 1, map_off)
	all := []SectionInfo{@allocator: a}
	all << SectionInfo{
		kind:   0x0000
		count:  1
		offset: 0
	}
	id_counts := [6]int{pool.strings.len, pool.types.len, pool.protos.len, pool.fields.len, pool.methods.len, classes.len}
	id_offs := [6]int{string_ids_off, type_ids_off, proto_ids_off, field_ids_off, method_ids_off, class_defs_off}
	for i in 0..6 {
		if id_counts[i] > 0 {
			all << SectionInfo{
				kind:   i + 1
				count:  id_counts[i]
				offset: id_offs[i]
			}
		}
	}
	for s in dw.sections {
		all << s
	}
	w.write_u32(u32(all.len))
	for s in all {
		w.write_u16(u16(s.kind))
		w.write_u16(0)
		w.write_u32(u32(s.count))
		w.write_u32(u32(s.offset))
	}
	file_size :: w.data.len
	// id sections
	for i, id in pool.string_order {
		binary.write_le_u32(&w.data, string_ids_off + 4 * i, u32(string_data_off[id]))
	}
	for i, id in pool.type_order {
		binary.write_le_u32(&w.data, type_ids_off + 4 * i, u32(pool.string_index[pool.types[id]]))
	}
	for i, id in pool.proto_order {
		proto :: pool.protos[id]
		at :: proto_ids_off + 12 * i
		binary.write_le_u32(&w.data, at, u32(pool.string_index[proto.shorty_string_id]))
		binary.write_le_u32(&w.data, at + 4, u32(pool.type_index[proto.return_type_id]))
		binary.write_le_u32(&w.data, at + 8, u32(proto_params_off[id]))
	}
	for i, id in pool.field_order {
		f :: pool.fields[id]
		at :: field_ids_off + 8 * i
		binary.write_le_u16(&w.data, at, u16(pool.type_index[f.owner_type_id]))
		binary.write_le_u16(&w.data, at + 2, u16(pool.type_index[f.kind]))
		binary.write_le_u32(&w.data, at + 4, u32(pool.string_index[f.name_string_id]))
	}
	for i, id in pool.method_order {
		m :: pool.methods[id]
		at :: method_ids_off + 8 * i
		binary.write_le_u16(&w.data, at, u16(pool.type_index[m.owner_type_id]))
		binary.write_le_u16(&w.data, at + 2, u16(pool.proto_index[m.kind]))
		binary.write_le_u32(&w.data, at + 4, u32(pool.string_index[m.name_string_id]))
	}
	for i, ci in dw.class_order {
		c :: classes[ci]
		at :: class_defs_off + 32 * i
		binary.write_le_u32(&w.data, at, u32(pool.type_index[pool.type_id(type_desc(c.name, a))]))
		binary.write_le_u32(&w.data, at + 4, u32(c.access))
		binary.write_le_u32(&w.data, at + 8, if c.super_name == '' {
			c_no_index
		} else {
			u32(pool.type_index[pool.type_id(type_desc(c.super_name, a))])
		})
		binary.write_le_u32(&w.data, at + 12, u32(interfaces_off[ci]))
		binary.write_le_u32(&w.data, at + 16, if c.source_file == '' { c_no_index } else { u32(pool.string_index[pool.string_id(c.source_file)]) })
		binary.write_le_u32(&w.data, at + 20, if dir_of_class[ci] < 0 { u32(0) } else { u32(dirs[dir_of_class[ci]].offset) })
		binary.write_le_u32(&w.data, at + 24, u32(class_data_off[ci]))
		binary.write_le_u32(&w.data, at + 28, u32(static_values_off[ci]))
	}
	// header
	magic :: dex_magic(conv.min_api)
	for i in 0..8 {
		w.data[i] = magic[i]
	}
	binary.write_le_u32(&w.data, 32, u32(file_size))
	binary.write_le_u32(&w.data, 36, u32(c_header_size))
	binary.write_le_u32(&w.data, 40, u32(0x12345678))
	binary.write_le_u32(&w.data, 52, u32(map_off))
	sizes := [14]int{
		pool.strings.len,
		string_ids_off,
		pool.types.len,
		type_ids_off,
		pool.protos.len,
		proto_ids_off,
		pool.fields.len,
		field_ids_off,
		pool.methods.len,
		method_ids_off,
		classes.len,
		class_defs_off,
		file_size - data_off,
		data_off,
	}
	for i, v in sizes {
		binary.write_le_u32(&w.data, 56 + 4 * i, if v == 0 && i % 2 == 1 && sizes[i - 1] == 0 { u32(0) } else { u32(v) })
	}
	hasher := sha1.make_hasher()
	hasher.write(w.data.slice_view(32, w.data.len))
	digest :: hasher.digest()
	for i in 0..sha1.size {
		w.data[12 + i] = digest[i]
	}
	binary.write_le_u32(&w.data, 8, adler32.sum_bytes(w.data.slice_view(12, w.data.len)))
	return w.data
}

// dex_magic returns the dex file magic for the minimum API level `min_api`, like `d8`.
fn dex_magic(min_api int) string {
	if min_api >= 28 {
		return 'dex\n039\0'
	}
	if min_api >= 26 {
		return 'dex\n038\0'
	}
	if min_api >= 24 {
		return 'dex\n037\0'
	}
	return 'dex\n035\0'
}

// utf16_length returns the UTF-16 code unit count of the modified UTF-8 text `s`.
fn utf16_length(s string) int {
	count := 0
	for i in 0..s.len {
		if (s[i] & 0xc0) != 0x80 {
			count++
		}
	}
	return count
}
