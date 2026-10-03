fn test_infer_substr_len_type() {
	warmup := 'abc'.substr(0, 1)
	assert warmup.len == 1
}
