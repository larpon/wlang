struct Node {
	v int
}

fn test_in_array_of_structs_literal() {
	assert Node{v: 1} in [Node{v: 1}, Node{v: 2}]
	assert Node{v: 9} !in [Node{v: 1}, Node{v: 2}]

	fixed := [2]Node{}
	assert Node{v: 0} in fixed
	assert Node{v: 7} !in fixed

	assert Node{v: 1} == Node{v: 1}
	assert Node{v: 1} != Node{v: 2}

	println('ok')
}
