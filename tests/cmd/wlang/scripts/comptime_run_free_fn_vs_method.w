// function declared BEFORE the method with thte same name
fn thing() string {
	return 'free-thing'
}

struct Widget {
	x int
}

fn (w Widget) thing() int {
	return w.x
}

fn use_free() string {
	return thing()
}

fn use_free_join() string {
	return join('a', 'b', 'c')
}

fn use_method_join() string {
	parts := ['x', 'y', 'z']
	return parts.join('-')
}

free_at_comptime :: $run use_free()
free_join_at_comptime :: $run use_free_join()
method_join_at_comptime :: $run use_method_join()

println(free_at_comptime)
assert free_at_comptime == 'free-thing'

println(free_join_at_comptime)
assert free_join_at_comptime == 'abc'

println(method_join_at_comptime)
assert method_join_at_comptime == 'x-y-z'

// Same, but at runtime
w := Widget{x: 42}
println(w.thing().str())
assert w.thing() == 42
assert thing() == 'free-thing'
assert ['x', 'y', 'z'].join('-') == 'x-y-z'
