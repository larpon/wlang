struct Pt2 {
	x int
}

fn test_array_equality() {
	a1 :: [1, 2, 3]
	a2 :: [1, 2, 3]
	a3 :: [3, 2, 1]
	assert a1 == a2
	assert a1 != a3
	e1 :: []int{}
	e2 :: []int{}
	assert e1 == e2
	assert e1 != a1
	s1 :: ['a', 'b']
	s2 :: ['a', 'b']
	s3 :: ['a', 'c']
	assert s1 == s2
	assert s1 != s3
	p1 :: [Pt2{x: 1}, Pt2{x: 2}]
	p2 :: [Pt2{x: 1}, Pt2{x: 2}]
	p3 :: [Pt2{x: 1}, Pt2{x: 9}]
	assert p1 == p2
	assert p1 != p3
	n1 :: [[1, 2], [3]]
	n2 :: [[1, 2], [3]]
	n3 :: [[1, 2], [4]]
	assert n1 == n2
	assert n1 != n3
	println('ok')
}
