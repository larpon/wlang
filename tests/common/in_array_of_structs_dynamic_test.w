struct Node {
	v int
}

struct Pt {
	name string
	x    int
}

struct Wrap {
	pts []int
}

fn test_in_array_of_structs_dynamic() {
	a := []Node{}
	a << Node{v: 1}
	a << Node{v: 2}
	assert Node{v: 1} in a
	assert Node{v: 3} !in a
	n :: Node{v: 2}
	assert n in a

	b := []Pt{}
	b << Pt{name: 'one', x: 1}
	b << Pt{name: 'two', x: 2}
	assert Pt{name: 'one', x: 1} in b
	assert Pt{name: 'one', x: 2} !in b

	m := [][]int{}
	m << [1, 2]
	m << [3, 4]
	assert [1, 2] in m
	assert [1, 5] !in m

	w := []Wrap{}
	w << Wrap{pts: [1]}
	assert Wrap{pts: [1]} in w
	assert Wrap{pts: [2]} !in w

	println('ok')
}
