@[params]
struct Conf {
	x int = 1
	y int = 2
}

fn f(c Conf) int {
	return c.x + c.y
}

fn test_attribute_params_attr() {
	assert f() == 3
	assert f(x: 10) == 12
	assert f(x: 10, y: 20) == 30
}
