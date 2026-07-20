pub enum Ka {
	ident
	index
	eq
	other
}

pub enum Kb {
	ident
	index
	eq
	extra
}

pub struct Chunk {
	kind Ka
}

pub struct Machine {
	chunk Chunk
}

pub fn (c Chunk) emit(k Kb) Kb {
	if c.kind == .ident {
		return k
	}
	return .extra
}

pub fn make_machine() Machine {
	return Machine{chunk: Chunk{kind: .ident}}
}

pub fn (m Machine) first(k Kb) Kb {
	return m.chunk.emit(k)
}

pub fn from_int(n int) Ka {
	return match n {
		0 { .ident }
		1, 2 { .index }
		else { .other }
	}
}

pub fn kind_name(k Ka) string {
	return match k {
		.ident { 'ident' }
		.index { 'index' }
		else { 'other' }
	}
}
