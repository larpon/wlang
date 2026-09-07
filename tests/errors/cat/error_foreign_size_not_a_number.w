libcsize :: $system_library 'libc'

@[foreign: libcsize; size: 'x']
struct Mirror {
	a int
}

fn main() {
	m := Mirror{}
	println('${m.a}')
}
