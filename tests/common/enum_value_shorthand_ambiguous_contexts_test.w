$import './test_modules/enumshortmod' as esm

fn test_enum_value_shorthand_ambiguous_contexts() {
	m := esm.make_machine()
	assert m.chunk.emit(.index) == esm.Kb.index
	assert m.first(.eq) == esm.Kb.eq
	assert esm.from_int(0) == .ident
	assert esm.from_int(2) == esm.Ka.index
	assert esm.from_int(9) == .other
	assert esm.kind_name(esm.Ka.index) == 'index'
	other := esm.Chunk{kind: .other}
	assert other.emit(.ident) == .extra
	assert esm.kind_name(other.kind) == 'other'
}
