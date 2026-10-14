$import mem
$import w
$import w.code
$import w.vm

$test {
	backends: c // a VM, building a VM, then running a program is > 60 min. currently...
}

vm_runs_program :: r"
// build a VM with the `w.code` module and run a simple program with that vm.
$import mem
$import w
$import w.code
$import w.vm

fn main() {
	al := mem.default_allocator()
	i := code.interpret(
		input:     w.Input{
			source: 'x := 40 + 2\nprintln(\'program: \${x}\')\nx == 42'
			type:   .code
		}
		vm_config: vm.Config{
			allocator: al
		}
		allocator: al
	) or { panic(err.msg()) }
	assert i.vm.errors.len == 0
	assert i.vm.format_value(i.vm.stack_last_popped()) == 'true'
	println('second VM: done')
	i.shutdown()
}
"

fn test_vm_builds_vm_that_runs_program() {
	al := mem.default_allocator()
	i := code.interpret(
		input:     w.Input{
			source: vm_runs_program
			type:   .code
		}
		vm_config: vm.Config{
			allocator: al
		}
		allocator: al
	) or { panic(err.msg()) }
	assert i.vm.errors.len == 0
	i.shutdown()
}
