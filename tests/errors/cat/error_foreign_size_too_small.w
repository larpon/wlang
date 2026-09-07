libcsize :: $system_library 'libc'

@[foreign: libcsize; size: 2]
struct Mirror {
	a int
}

fn main() {
	m := Mirror{}
	println('${m.a}')
}
