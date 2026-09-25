pub enum Kind as u8 {
	nil
	pointer
	number
}

pub fn kind_of(i int) Kind {
	return match i {
		0 { Kind.nil }
		1 { Kind.pointer }
		else { Kind.number }
	}
}
