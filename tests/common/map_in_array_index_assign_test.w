struct MapFieldArray {
	maps []#[string]int
}

struct Counter {
	n int
}

fn (c &Counter) inc() {
	c.n++
}

fn test_map_in_array_index_assign() {
	a := []#[string]int{}
	a << #[string]int{}
	a[0]['x'] = 5
	for i := 0; i < 20; i++ {
		a[0]['k${i}'@temp] = i
	}
	assert a[0].len == 21
	assert a[0]['x'] == 5
	assert a[0]['k19'] == 19

	r := MapFieldArray{}
	r.maps << #[string]int{}
	r.maps[0]['y'] = 7
	assert r.maps[0].len == 1
	assert r.maps[0]['y'] == 7

	mm := []#[string]#[string]int{}
	mm << #[string]#[string]int{}
	mm[0]['o'] = #[string]int{}
	mm[0]['o']['i'] = 9
	assert mm[0]['o']['i'] == 9

	ac := []#[string]Counter{}
	ac << #[string]Counter{}
	ac[0]['c'] = Counter{n: 1}
	ac[0]['c'].inc()
	assert ac[0]['c'].n == 2
	println('ok')
}
