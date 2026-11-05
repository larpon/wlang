struct Pt {
	x int
	y int
}

fn test_anon_fn_invoke_decl() {
	println(fn() int {
		return 7
	}())
	x :: fn() int {
		return 8
	}()
	assert x + 1 == 9
	assert fn(a int, b int) int {
		return a * b
	}(3, 4) == 12
	s :: fn() string {
		return 'hi'
	}()
	assert s == 'hi'
	p :: fn() Pt {
		return Pt{x: 1, y: 2}
	}()
	assert p.x + p.y == 3
	t := spawn fn() int {
		return 42
	}()
	assert t.wait() == 42
	println('ok')
}
