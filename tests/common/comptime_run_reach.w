struct Vec {
	x int
	y int
}

fn (v Vec) dot(o Vec) int {
	return v.x * o.x + v.y * o.y
}

scale :: 2

fn base() Vec {
	return Vec{x: 3, y: 4}
}

fn calc() int {
	v := base()
	if v == Vec{x: 3, y: 4} {
		return v.dot(v) * scale
	}
	return 0
}

fn describe() string {
	v :: base()
	return 'vec ${v.x},${v.y}'
}

n :: $run calc()
s :: $run describe()

fn main() {
	assert n == 50
	assert s == 'vec 3,4'
	assert calc() == n
	assert describe() == s
}
