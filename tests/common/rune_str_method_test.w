fn test_rune_str_method() {
	r := `€`
	assert '${r}' == '€'
	assert r.str() == '€'
	r2 :rune: `a`
	assert r2.str() == 'a'
	assert `b`.str() == 'b'
	n := u32(65)
	assert rune(n).str() == 'A'
	assert '${rune(n)}' == 'A'
	x := rune(0x20AC)
	assert x.str() == '€'
	assert '${x}' == '€'
}
