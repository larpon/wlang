struct Player {
	name   string
	scores []int
}

fn build() string {
	scores := []int{}
	scores << 3
	scores << 9
	p :: Player{
		name:   'game'
		scores: scores
	}
	return '${p}'
}

fn test_comptime_run_string_inter_int_array_field() {
	r :: $run build()
	println(r)
	assert r.len > 0
}
