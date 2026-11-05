struct Point {
	x int
	y int
}

alias Pos = Point
alias PosRef = &Pos

struct Name {
	text string
	nums [2]int
}

fn read_x(p &PosRef) int {
	return p.x
}

fn read_y(p &&Point) int {
	return p.y
}

fn read_text(n &&Name) string {
	return n.text
}

fn read_num(n &&Name) int {
	return n.nums[1]
}

fn test_member_through_ref_to_ref_alias() {
	v := Pos{x: 4, y: 5}
	r := &v
	assert read_x(&r) == 4
	refs := [r]
	elem :: &refs[0]
	assert elem.y == 5
}

fn test_member_through_ref_to_ref() {
	v := Point{x: 4, y: 5}
	r := &v
	assert read_y(&r) == 5
	n := Name{text: 'abc', nums: [2]int{1, 2}}
	nr := &n
	assert read_text(&nr) == 'abc'
	assert read_num(&nr) == 2
}
