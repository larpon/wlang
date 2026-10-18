$import mem

$load './parser_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_fn_expr_scope_results() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('fn add(a int, b int) int { a + b }', a) == 'fn add(a int, b int) int { (a + b) }'
	assert scope_string('f :: fn (a int) { a }', a) == 'f :: fn (a int) { a }'
	assert scope_string('fn v(a ...int) { a }', a) == 'fn v(a ...int) { a }'
	assert scope_string('fn r(p &int) &int { p }', a) == 'fn r(p &int) &int { p }'
	assert scope_string('fn (s string) m() int { 1 }', a) == 'fn (s string) m() int { 1 }'
	assert scope_string('fn outer() { x := 1; f := fn [x] () { x } }', a) == 'fn outer() { x := 1f := fn [x] () { x } }'
}
