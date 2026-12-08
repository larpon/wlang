$import mem
$import w
$import w.bytecode.vm
$import w.code

fn expect(want string) {
	println('@@want ${want}')
}

c_program :: "libm :: \$library './w_selfhost_no_such_libm.so'\nfn cos(x f64) f64 \$foreign libm\nfn main() {\n\tprintln(cos(0.0) == 1.0)\n}\n"

fn resolve_to_libm(lib_key string) !string {
	if lib_key == './w_selfhost_no_such_libm.so' {
		return 'libm.so.6'
	}
	return ''
}

fn resolve_fails(lib_key string) !string {
	return error('no path for ${lib_key}')
}

fn run(resolver vm.FFIUserLibResolver, al mem.Allocator) string {
	res := code.interpret(
		input:     w.Input{
			source: c_program
			type:   .code
		}
		vm_config: vm.Config{
			ffi_user_lib_resolver: resolver
			allocator:             al
		}
		allocator: al
	) or { return err.msg() }
	msg :: if res.vm.errors.len > 0 { res.vm.errors[0].text } else { '' }
	res.shutdown()
	return msg
}

fn main() {
	al := mem.default_allocator()
	println(run(resolve_to_libm, al))
	expect('true|')
	println(run(resolve_fails, al).contains('The user-supplied resolver also failed: no path for ./w_selfhost_no_such_libm.so'))
	expect('true')
	println(run(nil, al).contains('Usually this is because the library could not be found'))
	expect('true')
}
