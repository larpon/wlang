$load './loaded_spawn_fns.w'

fn test_spawn_in_loaded_file() {
	assert spawn_doubles(4) == 12
}
