$import math
$import './helper' as helper
$load './values.w'

pub enum Color {
	red
	green
	blue
}

pub struct Point {
	x int
	y int
}

pub fn answer() int {
	return c_answer
}

pub fn greeting() string {
	return c_greeting
}

pub fn doubled(n int) int {
	return helper.double(n)
}

pub fn abs_val(x f64) f64 {
	return math.abs(x)
}

pub fn is_green() bool {
	c := Color.green
	return c == Color.green
}

pub fn point_sum(x int, y int) int {
	p := Point{x: x, y: y}
	return p.x + p.y
}

pub fn is_loaded_green() bool {
	c := LoadedColor.green
	return c == LoadedColor.green
}

pub fn loaded_point_sum(x int, y int) int {
	p := LoadedPoint{x: x, y: y}
	return p.x + p.y
}
