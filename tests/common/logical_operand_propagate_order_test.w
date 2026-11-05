struct Trace {
	calls []string
}

fn (t &Trace) step(tag string, v bool) !bool {
	t.calls << tag
	return v
}

fn (t &Trace) run() !bool {
	a :: t.step('a', false)! || t.step('b', true)! && t.step('c', false)!
	b := t.step('d', true)! || t.step('e', true)!
	if t.step('f', false)! && t.step('g', true)! {
		return false
	}
	return !a && b
}

fn test_logical_operand_propagate_order() {
	t := Trace{}
	assert t.run() or { false }
	assert t.calls.join(' ', context.temp_allocator) == 'a b c d f'
}

fn (t &Trace) open() bool {
	t.calls << 'open'
	return t.calls.len < 2
}

fn (t &Trace) bake() !bool {
	t.calls << 'bake'
	return false
}

fn (t &Trace) check() !bool {
	changed := false
	if t.open() && !t.bake()! {
		changed = true
	}
	return changed
}

fn test_logical_operand_left_runs_first() {
	t := Trace{}
	assert t.check() or { false }
	assert t.calls.join(' ', context.temp_allocator) == 'open bake'
}
