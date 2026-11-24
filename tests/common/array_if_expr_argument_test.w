struct Lists {
	items [][]int
	names []string
}

fn add(out &[]int, v int) {
	out << v
}

fn add_many(out &[]int, n int) {
	for i in 0..n {
		out << i
	}
}

fn set(m &#[string]int, key string) {
	m[key] = 1
}

fn test_if_expr_argument_passes_the_array() {
	a := []int{cap: 1}
	b := []int{}
	// Tests `if` expression passed as argument that itself pass an array or map *by reference* and not a copy
	add(if a.len == 0 { &a } else { &b }, 1)
	assert a == [1] && b.len == 0
	// growing past capacity should grow `a` and not free buffer of `a`
	add_many(if a.len > 0 { &a } else { &b }, 100)
	assert a.len == 101 && a[0] == 1 && a[100] == 99
	n := 2
	add(if n == 1 { &b } else if n == 2 { &a } else { &b }, 7)
	assert a.len == 102 && a[101] == 7 && b.len == 0
	add(if n == 2 {
		if a.len > 0 {
			&b
		} else {
			&a
		}
	} else { &a }, 3)
	assert b == [3]
}

fn test_if_expr_argument_fields_and_elements() {
	l := Lists{
		items: [[1], [2]]
	}
	add(if l.items.len > 1 { &l.items[1] } else { &l.items[0] }, 5)
	assert l.items[1] == [2, 5] && l.items[0] == [1]
}

fn test_if_expr_argument_map() {
	m := #[string]int{}
	other := #[string]int{}
	set(if m.len == 0 { &m } else { &other }, 'k')
	assert m['k'] == 1 && other.len == 0
}
