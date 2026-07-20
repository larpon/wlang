pub struct Point {
	x int
	y int
}

pub fn sum_of_new_point() int {
	point := &Point{x: 5, y: 6}
	return point.x + point.y
}
