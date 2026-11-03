enum Kind {
	first
	second
	third = 7
}

struct Instr {
	imm int
}

struct Program {
	instr Instr
}

fn kind_of(instr Instr) Kind {
	return Kind(instr.imm)
}

fn kind_of_ref(instr &Instr) Kind {
	return Kind(instr.imm)
}

fn test_cast_struct_field_to_enum() {
	instr := Instr{imm: 1}
	assert Kind(instr.imm) == .second
	assert kind_of(Instr{imm: 7}) == .third
	assert kind_of_ref(&instr) == .second
	prog := Program{instr: Instr{imm: 7}}
	assert Kind(prog.instr.imm) == .third
	assert Kind((instr.imm)) == .second
}
