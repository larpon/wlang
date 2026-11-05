struct Board {
	rows  [][]int
	names #[string]int
}

fn build() string {
	m :: #{'a': 1, 'b': 2}
	rows := [][]int{}
	inner := []int{}
	inner << 7
	inner << 8
	rows << inner
	b :: Board{
		rows:  rows
		names: m
	}
	return '${m} ${rows} ${b}'
}

fn test_comptime_run_string_inter_containers() {
	r :: $run build()
	println(r)
	assert r.len > 0
}
