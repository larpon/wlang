c_vowels :[5]u8: [`a`, `e`, `i`, `o`, `u`]

fn test_array_in_conditions() {
	if 2 in [1, 2, 3] {
		assert true
	} else {
		assert false
	}
	if 7 !in [1, 2, 3] {
		assert true
	} else {
		assert false
	}

	x := 3
	if x in [1, 2, 3] && x > 0 {
		assert true
	} else {
		assert false
	}
	if 9 !in [1, 2, 3] || false {
		assert true
	} else {
		assert false
	}

	label :: if `e` in c_vowels { 'vowel' } else { 'consonant' }
	assert label == 'vowel'

	count := 0
	word :: 'sequoia'
	for i := 0; i < int(word.len); i = i + 1 {
		if word.str[i] in c_vowels {
			count = count + 1
		}
	}
	assert count == 5
}
