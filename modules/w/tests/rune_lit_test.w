fn test_rune_literal_values() {
	assert ` ` == rune(32)
	assert `a` == rune(97)
	assert `b` == rune(98)
	assert `Z` == rune(90)
	assert `🌍` == rune(0x1F30D)
	assert `\n` == rune(10)
	assert `\`` == rune(96)
}

fn test_rune_decl() {
	r :: `a`
	assert r == rune(97)
	r2 :rune= `a`
	assert r2 == rune(97)
}
