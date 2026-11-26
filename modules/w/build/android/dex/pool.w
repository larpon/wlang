// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

struct ProtoEntry {
	shorty_string_id int
	return_type_id   int
	param_type_ids   []int
}

struct MemberIds {
	owner_type_id  int
	name_string_id int
	kind           int // type id of field or method proto id
}

enum SortKind {
	strings
	types
	protos
	fields
	methods
}

struct Pool {
	strings      []string
	string_ids   #[string]int
	types        []int
	type_ids     #[string]int
	protos       []ProtoEntry
	proto_ids    #[string]int
	fields       []MemberIds
	field_ids    #[string]int
	methods      []MemberIds
	method_ids   #[string]int
	string_index []int
	type_index   []int
	proto_index  []int
	field_index  []int
	method_index []int
	string_order []int // ids are sorted
	type_order   []int
	proto_order  []int
	field_order  []int
	method_order []int
	allocator    mem.Allocator
}

fn new_pool(a mem.Allocator) &Pool {
	return &Pool{
		strings:    []string{@allocator: a}
		string_ids: #[string]int{@allocator: a}
		types:      []int{@allocator: a}
		type_ids:   #[string]int{@allocator: a}
		protos:     []ProtoEntry{@allocator: a}
		proto_ids:  #[string]int{@allocator: a}
		fields:     []MemberIds{@allocator: a}
		field_ids:  #[string]int{@allocator: a}
		methods:    []MemberIds{@allocator: a}
		method_ids: #[string]int{@allocator: a}
		allocator:  a
		@allocator: a
	}
}

fn (p &Pool) string_id(s string) int {
	if s in p.string_ids {
		return p.string_ids[s]
	}
	id :: p.strings.len
	p.strings << s
	p.string_ids[s] = id
	return id
}

fn (p &Pool) type_id(desc string) int {
	if desc in p.type_ids {
		return p.type_ids[desc]
	}
	id :: p.types.len
	p.types << p.string_id(desc)
	p.type_ids[desc] = id
	return id
}

fn shorty_char(desc string) u8 {
	return if desc[0] == `[` { `L` } else { desc[0] }
}

fn (p &Pool) proto_id(desc string) int {
	if desc in p.proto_ids {
		return p.proto_ids[desc]
	}
	a :: p.allocator
	md :: parse_method_desc(desc, a)
	shorty := strings.new_builder(md.params.len + 1, a)
	shorty.write_byte(shorty_char(md.ret))
	params := []int{@allocator: a}
	for param in md.params {
		shorty.write_byte(shorty_char(param))
		params << p.type_id(param)
	}
	id :: p.protos.len
	p.protos << ProtoEntry{
		shorty_string_id: p.string_id(shorty.clone(a))
		return_type_id:   p.type_id(md.ret)
		param_type_ids:   params
	}
	p.proto_ids[desc] = id
	return id
}

fn (p &Pool) field_id(owner string, name string, desc string) int {
	key :: '${owner}.${name}:${desc}'@(p.allocator)
	if key in p.field_ids {
		return p.field_ids[key]
	}
	id :: p.fields.len
	p.fields << MemberIds{
		owner_type_id:  p.type_id(type_desc(owner, p.allocator))
		name_string_id: p.string_id(name)
		kind:           p.type_id(desc)
	}
	p.field_ids[key] = id
	return id
}

fn (p &Pool) method_id(owner string, name string, desc string) int {
	key :: '${owner}.${name}${desc}'@(p.allocator)
	if key in p.method_ids {
		return p.method_ids[key]
	}
	id :: p.methods.len
	p.methods << MemberIds{
		owner_type_id:  p.type_id(type_desc(owner, p.allocator))
		name_string_id: p.string_id(name)
		kind:           p.proto_id(desc)
	}
	p.method_ids[key] = id
	return id
}

fn (p &Pool) final_index(kind RefKind, id int) int {
	return match kind {
		.string_ref { p.string_index[id] }
		.type_ref { p.type_index[id] }
		.field_ref { p.field_index[id] }
		.method_ref { p.method_index[id] }
		.no_ref { 0 }
	}
}

fn compare_int(x int, y int) int {
	return if x < y { -1 } else if x > y { 1 } else { 0 }
}

fn compare_bytes(x string, y string) int {
	n :: if x.len < y.len { x.len } else { y.len }
	for i in 0..n {
		if x[i] != y[i] {
			return if x[i] < y[i] { -1 } else { 1 }
		}
	}
	return compare_int(int(x.len), int(y.len))
}

fn (p &Pool) compare(kind SortKind, x int, y int) int {
	match kind {
		.strings {
			return compare_bytes(p.strings[x], p.strings[y])
		}
		.types {
			return compare_int(p.string_index[p.types[x]], p.string_index[p.types[y]])
		}
		.protos {
			px :: p.protos[x]
			py :: p.protos[y]
			by_ret :: compare_int(p.type_index[px.return_type_id], p.type_index[py.return_type_id])
			if by_ret != 0 {
				return by_ret
			}
			n :: if px.param_type_ids.len < py.param_type_ids.len { px.param_type_ids.len } else { py.param_type_ids.len }
			for i in 0..n {
				by_param :: compare_int(p.type_index[px.param_type_ids[i]], p.type_index[py.param_type_ids[i]])
				if by_param != 0 {
					return by_param
				}
			}
			return compare_int(px.param_type_ids.len, py.param_type_ids.len)
		}
		.fields, .methods {
			mx :: if kind == .fields { p.fields[x] } else { p.methods[x] }
			my :: if kind == .fields { p.fields[y] } else { p.methods[y] }
			by_owner :: compare_int(p.type_index[mx.owner_type_id], p.type_index[my.owner_type_id])
			if by_owner != 0 {
				return by_owner
			}
			by_name :: compare_int(p.string_index[mx.name_string_id], p.string_index[my.name_string_id])
			if by_name != 0 {
				return by_name
			}
			if kind == .fields {
				return compare_int(p.type_index[mx.kind], p.type_index[my.kind])
			}
			return compare_int(p.proto_index[mx.kind], p.proto_index[my.kind])
		}
	}
}

fn (p &Pool) sorted_ids(kind SortKind, count int) []int {
	a :: p.allocator
	ids := []int{len: count, @allocator: a}
	tmp := []int{len: count, @allocator: a}
	for i in 0..count {
		ids[i] = i
	}
	width := 1
	for width < count {
		for lo := 0; lo < count; lo += 2 * width {
			mid :: if lo + width < count { lo + width } else { count }
			hi :: if lo + 2 * width < count { lo + 2 * width } else { count }
			i := lo
			j := mid
			k := lo
			for k < hi {
				if i < mid && (j >= hi || p.compare(kind, ids[i], ids[j]) <= 0) {
					tmp[k] = ids[i]
					i++
				} else {
					tmp[k] = ids[j]
					j++
				}
				k++
			}
		}
		for i in 0..count {
			ids[i] = tmp[i]
		}
		width *= 2
	}
	return ids
}

fn (p &Pool) index_of_order(order []int) []int {
	index := []int{len: order.len, @allocator: p.allocator}
	for i, id in order {
		index[id] = i
	}
	return index
}

fn (p &Pool) sort() {
	p.string_order = p.sorted_ids(.strings, p.strings.len)
	p.string_index = p.index_of_order(p.string_order)
	p.type_order = p.sorted_ids(.types, p.types.len)
	p.type_index = p.index_of_order(p.type_order)
	p.proto_order = p.sorted_ids(.protos, p.protos.len)
	p.proto_index = p.index_of_order(p.proto_order)
	p.field_order = p.sorted_ids(.fields, p.fields.len)
	p.field_index = p.index_of_order(p.field_order)
	p.method_order = p.sorted_ids(.methods, p.methods.len)
	p.method_index = p.index_of_order(p.method_order)
}
