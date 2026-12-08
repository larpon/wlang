// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c
}

$import w
$import w.bytecode
$import w.bytecode.vm
$import w.bytecode.wbc
$import w.code
$import w.target
$import w.types

c_program :: 'struct Node {
	a u8
	p &u8 = nil
	s string
	b i64
}

g_nodes := [3]Node{}

fn node_b(n Node) i64 {
	return n.b + i64(\$sizeof(Node)) + i64(\$offsetof(Node.b))
}

nodes := []Node{}
nodes << Node{s: \'x\', b: 7}
g_nodes[1] = nodes[0]
println(node_b(g_nodes[1]))
'

struct Loaded {
	ts     &types.Types = nil
	memory &vm.Memory = nil
	root   bytecode.Fn
}

fn (l &Loaded) free() {
	l.memory.shutdown()
	l.memory.allocator.free(l.memory)
	l.ts.free()
}

fn load_for(bytes wbc.WByteCode, layout target.DataLayout) !Loaded {
	ts := types.new_types()
	memory := vm.new_memory(ts)
	memory.rt_types.layout = layout
	loaded := wbc.load(bytes, memory)!
	memory.compute_globals_layout()
	return Loaded{
		ts:     ts
		memory: memory
		root:   loaded.closure.fun
	}
}

fn find_struct(memory &vm.Memory, ident string) bytecode.RtType {
	for rt in memory.rt_types.types {
		if rt.kind == .struct && rt.ident == ident {
			return rt
		}
	}
	assert false, 'no struct `${ident}`'
	return bytecode.RtType{}
}

fn field_offsets(rt bytecode.RtType) []u32 {
	out := []u32{}
	for f in rt.fields {
		out << f.offset
	}
	return out
}

fn compile_program() !wbc.WByteCode {
	return code.to_wbc(
		input:    w.Input{
			source: c_program
			type:   .code
		}
		parallel: false
	)
}

fn test_wbc_lays_out_for_loading_host() {
	bytes := compile_program() or {
		assert false, err.msg()
		return
	}
	defer {
		bytes.free()
	}
	wide := load_for(bytes, target.host_64()) or {
		assert false, err.msg()
		return
	}
	defer {
		wide.free()
	}
	narrow := load_for(bytes, target.i386_sysv()) or {
		assert false, err.msg()
		return
	}
	defer {
		narrow.free()
	}

	wide_node := find_struct(wide.memory, 'Node')
	assert wide_node.size == 40
	assert wide_node.align == 8
	assert field_offsets(wide_node) == [u32(0), 8, 16, 32]
	narrow_node := find_struct(narrow.memory, 'Node')
	assert narrow_node.size == 24
	assert narrow_node.align == 4
	assert field_offsets(narrow_node) == [u32(0), 4, 8, 16]

	assert global_nodes_size(wide.memory) == 3 * 40
	assert global_nodes_size(narrow.memory) == 3 * 24
	assert wide.root.data_size > narrow.root.data_size
}

fn global_nodes_size(memory &vm.Memory) u32 {
	for slot in memory.global_slots {
		rt :: memory.rt_types.get(slot.type_id)
		if rt.kind == .fixed_array && memory.rt_types.get(rt.elem).ident == 'Node' {
			return slot.size
		}
	}
	assert false, 'no global slot of `g_nodes`'
	return 0
}

fn test_wbc_with_unknown_field_fails_to_load() {
	bytes := compile_program() or {
		assert false, err.msg()
		return
	}
	defer {
		bytes.free()
	}

	field_op :: u8(bytecode.OpCode.field)
	broken := bytes.clone()
	defer {
		broken.free()
	}
	is_patched := false
	for i in 0..broken.len - 4 {
		if broken[i] == field_op && broken[i + 3] == 0 && broken[i + 4] == 3 {
			broken[i + 4] = 9
			is_patched = true
			break
		}
	}
	assert is_patched
	loaded := load_for(broken, target.host_64()) or {
		assert err.msg().contains('out of range'), err.msg()
		return
	}
	loaded.free()
	assert false, 'a `.field` of an unknown field loads'
}
