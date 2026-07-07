struct Point {
	x int
	y int
}

fn sum_of_new_point() int {
	point := &Point{x: 5, y: 6}
	return point.x + point.y
}
