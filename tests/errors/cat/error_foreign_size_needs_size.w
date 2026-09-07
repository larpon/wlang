libcsize :: $system_library 'libc'

@[foreign: libcsize; align: 8]
struct Mirror {
	a int
}

fn main() {
	m := Mirror{}
	println('${m.a}')
}
