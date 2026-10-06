// w:fmt off
struct Box {
	v int
	w int
}

fn f(b int) Box {
	return Box{
		v: if b == 0 {
			// first
			1
		} else {
			// kept comment
			2
		}
		// between fields
		w: 3
	}
}

fn g() Box {
	return Box{
		v: 1

		// after blank
		w: 2
	}
}
