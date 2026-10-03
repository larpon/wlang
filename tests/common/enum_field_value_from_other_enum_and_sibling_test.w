enum Other {
	a = 100
	b
}

enum My {
	explicit_100 = 100
	derived      = Other.a
	z            = .derived
}

fn test_enum_field_value_from_other_enum_and_sibling() {
	assert My.explicit_100 == My.derived
	assert My.derived == My.z
}
