$import './test_modules/fixedarraymod' as fixedarraymod

fn test_array_literal_for_fixed_array_in_module() {
	q :: fixedarraymod.make_quad()
	assert q.octets[0] == 127
	assert q.octets[3] == 1
	println('${q.octets[0]} ${q.octets[3]}')
}
