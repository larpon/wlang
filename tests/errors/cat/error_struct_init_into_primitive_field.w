struct Handle {
	id u32
}

struct Ev {
	window u32
}

fn main() {
	e := Ev{
		window: Handle{
			id: 42
		}
	}
	println('${e.window}')
}
