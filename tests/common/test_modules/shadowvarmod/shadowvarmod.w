pub enum Mode {
	a
	b
}

pub struct Box {
	n int
}

pub fn (b &Box) pick(m Mode) int {
	return if m == .b { b.n } else { 0 }
}

// NOTE: run calls a method with an enum shorthand argument on a local with the same name as the module importing this one...
pub fn run() int {
	shadowouter := Box{
		n: 7
	}
	return shadowouter.pick(.b)
}
