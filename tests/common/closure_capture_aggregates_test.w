struct Pt {
	x int
	y f64
}

fn mk_pt(p Pt, arr []int, name string, cb fn (int) int) fn (f64) f64 {
	return fn [p, arr, name, cb](k f64) f64 {
		return f64(p.x + arr[1] + int(name.len) + cb(1)) * k + p.y
	}
}

fn mk_map_get(m #[string]int) fn (string) int {
	return fn [m](k string) int {
		return m[k]
	}
}

fn test_aggregate_captures() {
	m := #[string]int{}
	m['k'] = 9
	add :: fn(v int) int {
		return v + 100
	}
	g := mk_pt(Pt{x: 1, y: 0.5}, [1, 2, 3], 'abc', add)
	assert g(2.0) == 214.5 // (1 + 2 + 3 + 101) * 2 + 0.5
	assert mk_map_get(m)('k') == 9
}

struct Named {
	s string
}

fn mk_named(name string) fn () Named {
	return fn [name]() Named {
		return Named{
			s: name
		}
	}
}

fn mk_scaled(p Pt, m #[string]int) fn (f64) f64 {
	return fn [p, m](k f64) f64 {
		return f64(p.x + m['k']) * k + p.y
	}
}

fn test_aggregates_outlive_the_creating_fn() {
	assert mk_named('big')().s == 'big'
	m := #[string]int{}
	m['k'] = 9
	assert mk_scaled(Pt{x: 1, y: 0.5}, m)(2.0) == 20.5
}
