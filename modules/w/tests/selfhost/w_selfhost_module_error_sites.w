$import mem
$import w
$import w.code

fn expect(want string) {
	println('@@want ${want}')
}

fn print_error_sites(path string, al mem.Allocator) {
	c := code.compile(
		input:     w.Input{
			source: path
			type:   .file
		}
		allocator: al
	) or {
		lines := err.msg().split_into_lines(al)
		for i, line in lines {
			if i == 0 || line.starts_with('the module is imported by') {
				println(line)
			}
		}
		lines.free()
		return
	}
	c.free()
	println('compiled')
}

fn main() {
	al := mem.default_allocator()

	print_error_sites('tests/errors/cat/error_import_in_loaded_module_file.w', al)
	expect('innermod.w:2:2: error: `if v := <expr> { }` requires a call returning an option (`?`)|the module is imported by `\$import \'./innermod\'` at part.w:1:1|the module is imported by `\$import \'./test_modules/loadimportmod\'` at error_import_in_loaded_module_file.w:1:1')
}
