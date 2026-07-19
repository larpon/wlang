enum Ka {
	ident
	index
	eq
	other
}

enum Kb {
	ident
	index
	eq
	extra
}

struct Chunk {
	kind Ka
}

struct Machine {
	chunk Chunk
}

fn (c Chunk) emit(k Kb) Kb {
	if c.kind == .ident {
		return k
	}
	return .extra
}

fn make_machine() Machine {
	return Machine{chunk: Chunk{kind: .ident}}
}

fn (m Machine) first(k Kb) Kb {
	return m.chunk.emit(k)
}

fn from_int(n int) Ka {
	return match n {
		0 { .ident }
		1, 2 { .index }
		else { .other }
	}
}

fn kind_name(k Ka) string {
	return match k {
		.ident { 'ident' }
		.index { 'index' }
		else { 'other' }
	}
}
