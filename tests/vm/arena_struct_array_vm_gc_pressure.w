$import mem

struct Tok {
	kind int
	lex  string
}

struct Holder {
	toks  []Tok
	index int
}

fn (h &Holder) push(t Tok) {
	h.toks << t
}

fn (h &Holder) at(i int) Tok {
	return h.toks[i]
}

fn main() {
	arena := mem.make_arena(67108864)
	al := arena.allocator()
	h := &Holder{
		toks:       []Tok{@allocator: al}
		@allocator: al
	}
	for i in 0..800 {
		h.push(Tok{kind: i, lex: 'lex_${i}'})
		tmp := []int{len: 10, @allocator: al}
		if tmp.len != 10 {
			return
		}
	}
	for i in 0..800 {
		t := h.at(i)
		assert t.kind == i
	}
	assert h.at(7).lex == 'lex_7'
	println('ok')
	arena.free()
}
