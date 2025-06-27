module main

import os

struct Pos {
	a int
}

fn main() {
	a := 0x7B
	b := 0b01111011
	c := 0o173
	num := 1_000_000 // same as 1000000
	three := 0b0_11 // same as 0b11
	float_num := 3_122.55 // same as 3122.55
	hexa := 0xF_F // same as 255
	oct := 0o17_3 // same as 0o173
	aa := i64(123)
	bb := u8(42)
	cc := i16(12345)
	f := 1.0
	f0 := 42e1 // 420
	f1 := f64(3.14)
	f2 := f32(3.14)
	f3 := 123e-2 // 1.23
	f4 := 456e+2 // 45600
}
