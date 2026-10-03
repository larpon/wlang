enum Color {
	red
	green
	blue
}

struct Node {
	v int
}

fn test_in_array_of_enum_and_refs() {
	colors := []Color{}
	colors << Color.red
	colors << Color.blue
	assert Color.red in colors
	assert Color.blue in colors
	assert Color.green !in colors

	x := &Node{v: 1}
	y := &Node{v: 2}
	z := &Node{v: 3}
	nodes := []&Node{}
	nodes << x
	nodes << y

	assert x in nodes
	assert y in nodes
	assert z !in nodes

	runes := []rune{}
	runes << `a`
	runes << `ø`
	assert `a` in runes
	assert `ø` in runes
	assert `b` !in runes
}
