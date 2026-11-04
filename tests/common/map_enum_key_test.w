enum Kind {
	plus  = 3
	star  = 7
	slash = 10
}

alias BinOp = fn (a int, b int) int

add :: fn(a int, b int) int {
	return a + b
}

mul :: fn(a int, b int) int {
	return a * b
}

fn test_map_enum_key() {
	scores := #[Kind]int{}
	scores[.plus] = 100
	scores[.star] = 200
	scores[.slash] = 300
	assert scores[.plus] == 100
	assert scores[.star] == 200
	assert scores[.slash] == 300
	assert scores.len == 3

	assert .plus in scores
	assert .star in scores
	scores.delete(.star)
	assert .star !in scores
	assert scores.len == 2

	key_sum := 0
	val_sum := 0
	for k, v in scores {
		key_sum = key_sum + int(k)
		val_sum = val_sum + v
	}
	assert key_sum == int(Kind.plus) + int(Kind.slash) // 3 + 10
	assert val_sum == 100 + 300

	lu := #[Kind]BinOp{}
	lu[.plus] = add
	lu[.star] = mul
	assert lu[.plus](6, 7) == 13
	assert lu[.star](6, 7) == 42
	f := lu[.plus]
	assert f(20, 22) == 42

	println('map_enum_key ok')
}
