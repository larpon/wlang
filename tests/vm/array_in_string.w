fn main() {
	s := 'hi'
	assert s in ['yo', 'hi', 'ok']
	assert 'no' !in ['yo', 'hi', 'ok']

	sub := 'h'
	joined := '${sub}i'
	assert joined in ['yo', 'hi', 'ok']
}
