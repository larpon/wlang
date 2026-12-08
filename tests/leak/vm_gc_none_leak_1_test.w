$test {
	os: linux
	backends: c, jit // TODO: running the whole W pipeline is too slow for the VM
}

$import mem.leak
$import w
$import w.bytecode.vm
$import w.code

struct LeakTest {
	name             string
	source           string
	max_leaked_bytes u64
}

// NOTE: every case runs the whole self-hosted W VM pipeline (`code.interpret`) with the leak detecting
// allocator as the pipeline, VM and `context` allocator. After `shutdown()` everything should be released to the OS.
c_tolerance_bytes :: u64(0)

c_tests :: [
	LeakTest{name: 'empty_loop', max_leaked_bytes: c_tolerance_bytes, source: 'fn main() {
	for i := 0; i < 800000; i = i + 1 {
	}
	println(1)
}
'},
	LeakTest{name: 'int_arithmetic', max_leaked_bytes: c_tolerance_bytes, source: 'fn main() {
	sum := 0
	for i := 0; i < 800000; i = i + 1 {
		sum = sum + i
	}
	println(sum)
}
'},
	LeakTest{name: 'ffi_loop', max_leaked_bytes: c_tolerance_bytes, source: "libc :: $system_library 'libc'

fn rand() int $foreign libc
fn srand(seed u32) $foreign libc

fn main() {
	srand(1)
	acc := 0
	for i := 0; i < 400000; i = i + 1 {
		r :: rand()
		acc = acc + (r & 0xff)
	}
	println(acc)
}
"},
	LeakTest{name: 'addr_of_in_loop', max_leaked_bytes: c_tolerance_bytes, source: 'fn main() {
	acc := 0
	for i := 0; i < 200000; i = i + 1 {
		x :int: i
		y :int: i + 1
		px :: &x
		py :: &y
		acc = acc + *px + *py
	}
	println(acc)
}
'},
]

// leak_check runs `t.source` through the W VM pipeline and returns an error message if it fails or leaks more
// than `t.max_leaked_bytes`, `''` otherwise.
fn leak_check(t LeakTest) string {
	la := leak.make_allocator()
	al :: la.allocator()
	defer {
		la.free_leaks()
	}
	push_context {
		context.@allocator = al
		config := code.Config{
			input:     w.Input{
				source: t.source
				type:   .code
			}
			vm_config: vm.Config{
				allocator: al
			}
			allocator: al
		}
		res := code.interpret(config) or { return '${t.name}: interpret failed: ${err.msg()}'@temp }
		ran_ok :: res.result == .ok && res.vm.errors.len == 0
		res.shutdown()
		// the caller owns the `defines` map of the config
		config.defines.free()
		if !ran_ok {
			return '${t.name}: the program did not run OK'@temp
		}
	}
	if la.bad_frees > 0 || la.live_bytes > t.max_leaked_bytes {
		return '${t.name}: ${la.summary(context.temp_allocator)} > ceiling ${t.max_leaked_bytes} byte(s)'@temp
	}
	eprintln('[OK] ${t.name}: leaked=${la.live_bytes} byte(s) (<= ${t.max_leaked_bytes}), peak=${la.peak_bytes} byte(s)'@temp)
	return ''
}

fn test_vm_pipeline_leak_thresholds() {
	errs := []string{@allocator: context.temp_allocator}
	for t in c_tests {
		e :: leak_check(t)
		if e != '' {
			errs << e
		}
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@temp)
		}
		assert false, '${errs.len} W VM pipeline leak test(s) failed'
	}
}
