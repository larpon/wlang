enum Kind {
	dollar
	at
	ident
	number
}

fn test_array_in_enum() {
	k := Kind.at
	assert k in [Kind.dollar, .at]
	assert k in [.dollar, .at]
	assert Kind.number !in [Kind.dollar, .at]
	assert k !in [.ident, .number]
}
