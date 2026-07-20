pub fn answer() int {
	return 42
}

// NOTE: Added to test clashes against `mem.Allocator`
pub struct Allocator {
	tag int
}

pub enum Mode {
	one
	two
	three
}

pub fn mode_value(m Mode) int {
	return int(m)
}

pub struct Point {
	x int
	y int
}

pub alias Origin = Point

pub fn (o Origin) sum() int {
	return o.x + o.y
}

pub alias Flag = Mode

pub fn (f Flag) is_one() bool {
	return f == Flag.one
}

pub alias U32s = []u32

pub fn (u U32s) total() int {
	return u.len
}

pub alias Points = []Point

pub fn (p Points) head_x() int {
	return p[0].x
}

pub alias Triple = [3]int

pub fn (t Triple) first() int {
	return t[0]
}
