enum Kind {
	dollar
	at
	ident
	number
}

fn main() {
	k := Kind.at
	assert k in [Kind.dollar, Kind.at]
	assert k in [.dollar, .at]
	assert Kind.number !in [Kind.dollar, Kind.at]
	assert k !in [.ident, .number]
}
