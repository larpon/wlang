k :: 5

enum Other {
	x = 100
}

enum Enum {
	lit       = 7        // BasicLitExpr
	sibling   = lit      // IdentExpr via field_values
	const_ref = k        // IdentExpr via top-level DeclStmt
	other     = Other.x  // MemberExpr
	shorthand = .lit     // EnumValueExpr
	plus      = k + 1    // InfixExpr .plus
	minus     = k - 2    // InfixExpr .dash
	times     = k * 2    // InfixExpr .star
	neg       = -k       // PrefixExpr .dash
	bit_not   = ~0       // PrefixExpr .bit_not
	group     = -(k + 1) // GroupExpr (inside PrefixExpr)
}

fn main() {
	a :: Enum.plus
	assert a == Enum.plus
	assert int(a) == 6

	assert int(Enum.lit) == 7
	assert int(Enum.sibling) == 7
	assert int(Enum.const_ref) == 5
	assert int(Enum.other) == 100
	assert int(Enum.shorthand) == 7
	assert int(Enum.plus) == 6
	assert int(Enum.minus) == 3
	assert int(Enum.times) == 10
	assert int(Enum.neg) == -5
	assert int(Enum.bit_not) == -1
	assert int(Enum.group) == -6
}
