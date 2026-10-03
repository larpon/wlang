fn test_typeinfo_in_containers() {
	fields := []FieldInfo{}
	assert fields.len == 0

	xs := []TypeInfo{}
	xs << $typeof(int)
	xs << $typeof(string)
	assert xs.len == 2
	first := xs[0]
	assert first.name == 'int'
	assert first.size == 4

	m := #[string]TypeInfo{}
	m['i'] = $typeof(int)
	m['s'] = $typeof(string)
	ti := m['i']
	ts := m['s']
	assert ti.name == 'int'
	assert ts.name == 'string'

	println('${first.name} ${ti.name} ${ts.name}')
}
