$load './loaded_fixed_array_of_local_struct.w'
$import './test_modules/loadfamod' as lfa

fn test_load_fixed_array_of_local_struct() {
	assert loaded_vertex_probe() == 9.0
	assert loaded_vertices[0].x == 0.0
	assert !loaded_vertices[1].valid

	assert lfa.probe() == 9.0
}
