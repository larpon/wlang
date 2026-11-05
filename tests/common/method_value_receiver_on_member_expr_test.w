struct Point {
	x int
}

fn (p Point) bump() {
	p.x = p.x + 1
}

struct Container {
	p &Point
}

fn test_method_value_receiver_on_member_expr() {
	pt :: &Point{x: 5}
	c := Container{p: pt}
	c.p.bump()
	assert pt.x == 5
}
