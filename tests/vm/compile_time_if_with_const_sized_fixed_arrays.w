fn to_int(n int) int {
	return n
}

points :: $run to_int(320)

$if points > 1500 {
	$error('never happens')
}

count :: 4
reds :: [count]u8{255, 80, 255, 110}
greens :: [count]u8{200, 190, 100, 255}
blues :: [count]u8{60, 255, 220, 140}

fn main() {
	assert points == 320
	assert reds[0] == 255
	assert greens[3] == 255
	assert blues[2] == 220
}
