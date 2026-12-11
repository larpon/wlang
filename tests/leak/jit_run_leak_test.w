$test {
	os: linux
	backends: c, jit // TODO: running the whole W pipeline is too slow for the VM
}

$import mem.leak
$import w
$import w.code

c_sources :: [
	'fn main() {
	println(42)
}
',
	"struct Point {
	x int
	y int
}

fn main() {
	p := Point{
		x: 1
		y: 2
	}
	add := fn [p] (a int) int {
		return a + p.x + p.y
	}
	println('sum \${add(39)}')
}
",
]

fn test_jit_run_does_not_leak() {
	for src in c_sources {
		la := leak.make_allocator()
		al :: la.allocator()
		push_context {
			context.@allocator = al
			config := code.Config{
				input:     w.Input{
					source: src
					type:   .code
				}
				allocator: al
			}
			code.run_jit(config) or {
				assert false, 'run_jit failed: ${err.msg()}'
			}

			// the caller owns the `defines` map of the config
			config.defines.free()
		}
		assert la.bad_frees == 0 && la.live_bytes == 0, la.summary(context.temp_allocator)
		la.free_leaks()
	}
}
