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
	scores[Kind.plus] = 100
	scores[Kind.star] = 200
	scores[Kind.slash] = 300
	assert scores[Kind.plus] == 100
	assert scores[Kind.star] == 200
	assert scores[Kind.slash] == 300
	assert scores.len == 3

	assert Kind.plus in scores
	assert Kind.star in scores
	scores.delete(Kind.star)
	assert Kind.star !in scores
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
	lu[Kind.plus] = add
	lu[Kind.star] = mul
	assert lu[Kind.plus](6, 7) == 13
	assert lu[Kind.star](6, 7) == 42
	f := lu[Kind.plus]
	assert f(20, 22) == 42

	println('map_enum_key ok')
}
