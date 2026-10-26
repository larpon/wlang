fn test_string_type() {
	a1 :: 'a'
	assert $typeof(a1).name == 'string'
	a2 :string: 'a'
	assert $typeof(a2).name == 'string'
	a3 :: 'a'
	b3 :: 'b'
	assert $typeof(a3).name == 'string'
	assert $typeof(b3).name == 'string'
	ab :: "${'a'}${'b'}"
	assert $typeof(ab).name == 'string'
	assert ab == 'ab'
	lit :: '\${x}'
	assert $typeof(lit).name == 'string'
	assert lit == r'${x}'
}
