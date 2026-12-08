$test {
	os: linux
	backends: c, jit // TODO: running the whole W pipeline is too slow for the VM
}

$import mem.leak
$import w
$import w.bytecode.vm
$import w.code

struct GrowthTest {
	name   string
	source string
}

c_few_iterations :: 100
c_many_iterations :: 20000
c_tolerance_bytes :: u64(64)

// Test programs creating closures in loops - the VM used to have subtle leaks for closures that *captured* variables
// so these programs create many closures to see if memory is still leaking

c_tests :: [
	GrowthTest{name: 'no_captures', source: 'fn main() {
	sum := 0
	for i := 0; i < ITERATIONS; i++ {
		add_one := fn (x int) int {
			return x + 1
		}
		sum = add_one(sum)
	}
	println(sum)
}
'},
	GrowthTest{name: 'recursion', source: 'fn count_down(n int) int {
	if n == 0 {
		return 0
	}
	return count_down(n - 1)
}

fn main() {
	for i := 0; i < ITERATIONS; i++ {
		count_down(3)
	}
}
'},
	GrowthTest{name: 'captures_freed', source: 'struct Pair {
	a int
	b int
}

fn main() {
	sum := 0
	for i := 0; i < ITERATIONS; i++ {
		pair := Pair{a: i, b: 1}
		add_pair := fn [pair] (x int) int {
			return x + pair.a + pair.b
		}
		sum = add_pair(sum) % 1000
		add_pair.free()
	}
	println(sum)
}
'},
	GrowthTest{name: 'captures_freed_out_of_order', source: 'fn main() {
	sum := 0
	for i := 0; i < ITERATIONS; i++ {
		first := i
		second := i + 1
		add_first := fn [first] (x int) int {
			return x + first
		}
		add_second := fn [second] (x int) int {
			return x + second
		}
		sum = add_second(add_first(sum)) % 1000
		add_first.free()
		add_second.free()
	}
	println(sum)
}
'},
]

fn peak_bytes_of(name string, source string) !u64 {
	la := leak.make_allocator()
	al :: la.allocator()
	defer {
		la.free_leaks()
	}
	push_context {
		context.@allocator = al
		config := code.Config{
			input:     w.Input{
				source: source
				type:   .code
			}
			vm_config: vm.Config{
				allocator: al
			}
			allocator: al
		}
		res := code.interpret(config) or { return error('${name}: interpret failed: ${err.msg()}'@error) }
		ran_ok :: res.result == .ok && res.vm.errors.len == 0
		res.shutdown()
		// TODO: quirk caller own `defines` map
		config.defines.free()
		if !ran_ok {
			return error('${name}: program did not run OK'@error)
		}
	}
	if la.bad_frees > 0 || la.live_bytes > 0 {
		return error('${name}: ${la.summary(context.temp_allocator)}'@error)
	}
	return u64(la.peak_bytes)
}

fn test_vm_closure_memory_does_not_grow_with_closure_count() {
	errs := []string{@allocator: context.temp_allocator}
	for t in c_tests {
		few_source :: t.source.replace('ITERATIONS', '${c_few_iterations}'@temp, context.temp_allocator)
		many_source :: t.source.replace('ITERATIONS', '${c_many_iterations}'@temp, context.temp_allocator)
		few_peak := peak_bytes_of(t.name, few_source) or {
			errs << err.msg().clone(context.temp_allocator)
			continue
		}
		many_peak := peak_bytes_of(t.name, many_source) or {
			errs << err.msg().clone(context.temp_allocator)
			continue
		}
		if many_peak > few_peak + c_tolerance_bytes {
			errs << '${t.name}: peak ${few_peak} byte(s) for ${c_few_iterations} closures, ${many_peak} byte(s) for ${c_many_iterations}'@temp
		}
	}
	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@temp)
		}
		assert false, '${errs.len} W VM closure growth test(s) failed'
	}
}
