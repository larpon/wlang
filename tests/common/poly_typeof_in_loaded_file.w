$load './loaded_poly_typeof.w'

fn main() {
	assert kind_of(1) == 'int'
	assert kind_of(true) == 'bool'
	assert kind_of(1.5) == 'other'
}
