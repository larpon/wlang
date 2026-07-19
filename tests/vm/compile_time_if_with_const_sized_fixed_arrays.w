fn to_int(n int) int {
	return n
}

points :: $run to_int(320)

$if points > 1500 {
	$error('never happens')
}

count :: 4
reds :: [count]u8{u8(255), u8(80), u8(255), u8(110)} // TODO: fix these unnecessary `u8()` casts with a compile error pointing to running `w fmt`, which should then fix it...
greens :: [count]u8{u8(200), u8(190), u8(100), u8(255)}
blues :: [count]u8{u8(60), u8(255), u8(220), u8(140)}

fn main() {
	assert points == 320
	assert reds[0] == 255
	assert greens[3] == 255
	assert blues[2] == 220
}
