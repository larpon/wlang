$load './loaded_poly_typeof.w'

fn test_poly_typeof_in_loaded_file() {
	assert kind_of(1) == 'int'
	assert kind_of(true) == 'bool'
	assert kind_of(1.5) == 'other'
}
