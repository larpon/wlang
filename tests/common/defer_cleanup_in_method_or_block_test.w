$import mem

struct State {
	stack []int
}

struct Parser {
	state State
}

fn (p &Parser) check(ok bool) ! {
	if !ok {
		return error('no')
	}
}

fn (p &Parser) fail(msg string) int {
	return int(msg.len)
}

fn finish(p &Parser, ok bool) int {
	p.state.stack << 7
	defer {
		p.state.stack.delete(p.state.stack.len - 1)
	}
	if !ok && p.state.stack.len > 5 {
		return -3
	}
	i := 0
	for i < 2 {
		if i == 1 {
			p.check(ok) or {
				return p.fail('bad: ${err.msg()}'@error)
			}
		}
		i++
	}
	return p.state.stack.len
}

fn test_defer_cleanup_in_method_or_block() {
	p := Parser{
		state: State{
			stack: []int{@allocator: mem.default_allocator()}
		}
	}
	println(finish(&p, true))
	println(finish(&p, false))
	println(p.state.stack.len)
	p.state.stack.free()
}
