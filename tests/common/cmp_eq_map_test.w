struct Pt3 {
	x int
}

struct ItemsAndTags {
	items []int
	tags  #[string]int
}

fn test_map_equality() {
	m1 := #[string]int{}
	m1['a'] = 1
	m1['b'] = 2
	m2 := #[string]int{}

	m2['b'] = 2
	m2['a'] = 1
	assert m1 == m2
	m3 := #[string]int{}
	m3['a'] = 1
	m3['b'] = 9
	assert m1 != m3
	m4 := #[string]int{}
	m4['a'] = 1
	assert m1 != m4
	e1 :: #[string]int{}
	e2 :: #[string]int{}
	assert e1 == e2

	s1 := #[int]Pt3{}
	s1[1] = Pt3{x: 5}
	s2 := #[int]Pt3{}
	s2[1] = Pt3{x: 5}
	s3 := #[int]Pt3{}
	s3[1] = Pt3{x: 6}
	assert s1 == s2
	assert s1 != s3

	h1 :: ItemsAndTags{items: [1, 2], tags: #{'a': 1}}
	h2 :: ItemsAndTags{items: [1, 2], tags: #{'a': 1}}
	h3 :: ItemsAndTags{items: [1, 2], tags: #{'a': 2}}
	assert h1 == h2
	assert h1 != h3

	v1 := #[string][]int{}
	v1['x'] = [1, 2]
	v2 := #[string][]int{}
	v2['x'] = [1, 2]
	v3 := #[string][]int{}
	v3['x'] = [1, 9]
	assert v1 == v2
	assert v1 != v3
	println('ok')
}
