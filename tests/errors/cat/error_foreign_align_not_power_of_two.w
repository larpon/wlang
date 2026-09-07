libcsize :: $system_library 'libc'

@[foreign: libcsize; size: 16; align: 3]
struct Mirror {
	a int
}

fn main() {
	m := Mirror{}
	println('${m.a}')
}
