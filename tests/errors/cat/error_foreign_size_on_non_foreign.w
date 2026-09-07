libcsize :: $system_library 'libc'

@[size: 16]
struct Mirror {
	a int
}

fn main() {
	m := Mirror{}
	println('${m.a}')
}
