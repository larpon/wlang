enum Level {
	low  = 1
	min  = 1
	high = 2
}

fn test_str_of_duplicate_value_is_first_variant() {
	assert Level.low.str() == '.low'
	assert Level.min.str() == '.low'
	assert Level.high.str() == '.high'
}

fn test_cast_of_duplicate_value_is_first_variant() {
	n := 1
	level := Level(n)
	assert level == .low
	assert level == .min
	assert '${level}' == '.low'
}
