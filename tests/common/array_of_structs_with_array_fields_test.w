$import mem

struct Field {
	ident string
	tid   int
}

struct Rec {
	kind   int
	ident  string
	fields []Field
}

struct Reg {
	recs      []Rec
	allocator mem.Allocator
}

fn new_reg(allocator mem.Allocator) &Reg {
	r := &Reg{
		recs:       []Rec{cap: 4, @allocator: allocator}
		allocator:  allocator
		@allocator: allocator
	}
	r.recs << Rec{kind: 1, ident: 'string'}
	r.recs << Rec{kind: 2, ident: 'rune'}
	return r
}

fn (r &Reg) get(id int) Rec {
	return r.recs[id]
}

fn test_array_of_structs_with_array_fields() {
	arena := mem.make_arena(cap: 65536)
	al := arena.allocator()
	r := new_reg(al)
	g := r.get(0)
	assert g.kind == 1
	assert g.ident == 'string'
	g2 := r.get(1)
	assert g2.ident == 'rune'
	println('ok ${g.ident} ${g2.ident}')
	arena.free()
}
