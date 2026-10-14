$import mem

struct Val {
	kind int
	i    int
}

struct Obj {
	items []Val
}

struct Machine {
	code  []int
	stack []Val
	objs  []Obj
	out   []string
	alloc mem.Allocator
}

fn new_machine(code []int, alloc mem.Allocator) &Machine {
	return &Machine{
		code:       code
		stack:      []Val{@allocator: alloc}
		objs:       []Obj{@allocator: alloc}
		out:        []string{@allocator: alloc}
		alloc:      alloc
		@allocator: alloc
	}
}

fn (m &Machine) vpush(val Val) {
	m.stack << val
}

fn (m &Machine) vpop() Val {
	top := m.stack[m.stack.len - 1]
	m.stack.pop()
	return top
}

fn (m &Machine) build_obj(n int) {
	items := []Val{cap: 8, @allocator: m.alloc}
	base := m.stack.len - n
	sarr := m.stack
	for i := 0; i < n; i = i + 1 {
		elem := sarr[base + i]
		items << elem
	}
	for i := 0; i < n; i = i + 1 {
		m.vpop()
	}
	m.objs << Obj{items: items}
	m.vpush(Val{kind: 2, i: m.objs.len - 1})
}

fn (m &Machine) run() bool {
	for pc := 0; pc < m.code.len; pc = pc + 1 {
		op := m.code[pc]
		if op == 0 {
			m.vpush(Val{kind: 1, i: 42})
		} else if op == 2 {
			m.vpop()
		} else if op == 3 {
			b := m.vpop()
			a := m.vpop()
			m.vpush(Val{kind: 1, i: a.i + b.i})
		} else if op == 4 {
			m.build_obj(1)
		} else if op == 5 {
			target := m.vpop()
			if target.kind == 2 {
				ob := m.objs[target.i]
				oitems := ob.items
				m.vpush(Val{kind: 1, i: oitems.len})
			} else {
				return false
			}
		} else {
			m.out << 'done'
		}
	}
	return true
}

fn test_if_else_deeply_nested_if_else_push() {
	arena := mem.make_arena(cap: 1048576)
	al := arena.allocator()
	mc := new_machine([0, 4, 5, 9], al)
	ok := mc.run()
	assert ok
	assert mc.stack.len == 1
	top := mc.stack[0]
	assert top.kind == 1
	assert top.i == 1
	println('survived: ${ok} ${mc.stack.len}')
	arena.free()
}
