libcsize :: $system_library 'libc'

@[foreign: libcsize; size: 12; align: 8]
struct Mirror {
	a int
}

fn main() {
	m := Mirror{}
	println('${m.a}')
}
