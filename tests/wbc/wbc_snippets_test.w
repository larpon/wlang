// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c, jit // TODO: too slow for the VM
}

// Every snippet runs on the VM directly and through `.wbc` bytes in this process,
// both runs must give the same result and top of stack.
$import mem
$import os
$import w
$import w.bytecode.vm
$import w.code

c_snippets :: [14]string{
	'1',
	'true',
	'false',
	"println('hello')",
	'a := [1, 2, 3]
println(a)
a << 4
println(a)
assert a.len == 4',
	'fn add(a int, b int) int { return a + b }
println(add(40, 2))',
	'fn fact(n int) int {
  if n <= 1 { return 1 }
  return n * fact(n - 1)
}
println(fact(6))
assert fact(6) == 720',
	'struct Point { x int; y int }
p := Point{x: 3, y: 4}
println(p.x + p.y)',
	'enum Color { red; green; blue }
c := Color.green
println(c)',
	"\$import os\nos.puts(c'hello from W via puts!')",
	'a := [3]int{10, 20, 30}
println(a[0])',
	'union UU { i int; f f64 }
u := UU{i: 42}
println(u)',
	'arr :: [3]int{10, 20, 30}
println(arr[0])',
	'union UU { i int; f f64 }
u :: UU{i: 42}
println(u)',
}

// run_direct returns the result and top of stack of interpreting `path`.
fn run_direct(path string, a mem.Allocator) !string {
	i := code.interpret(
		input:    w.Input{
			source: path
			type:   .file
		}
		parallel: false
	)!
	defer {
		i.shutdown()
	}

	return '[${i.result}] ${i.vm.format_value(i.vm.stack_last_popped())}'@(a)
}

// run_via_wbc returns the result and top of stack of running the `.wbc` bytes of `path`.
fn run_via_wbc(path string, a mem.Allocator) !string {
	bytes := code.to_wbc(
		input:    w.Input{
			source: path
			type:   .file
		}
		parallel: false
	)!
	defer {
		bytes.free()
	}
	ran := code.run_wbc(bytes, vm.Config{})!
	defer {
		ran.loaded.shutdown()
	}
	return '[${ran.result}] ${ran.loaded.vm.format_value(ran.loaded.vm.stack_last_popped())}'@(a)
}

fn test_wbc_snippets() {
	a := context.temp_allocator
	for i, src in c_snippets {
		// NOTE: PID to keep parallel runs separate
		path := os.join_path(os.w_tmp_dir(a), 'wbc_snippet_${i}_${os.getpid()}.w'@(a), a)
		os.write_file(path, src, a) or { panic(err.msg()) }
		direct :: run_direct(path, a) or { panic('snippet ${i} direct failed: ${err.msg()}\nsrc: ${src}') }
		via_wbc := run_via_wbc(path, a) or { panic('snippet ${i} via .wbc failed: ${err.msg()}\nsrc: ${src}') }
		os.rm(path, a) or {}
		assert direct == via_wbc, 'snippet ${i} differs\nsrc: ${src}'
	}
}
