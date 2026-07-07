enum Season {
	spring
	summer
	autumn
	winter
}

fn (s Season) is_warm() bool {
	return s == .spring || s == .summer
}

fn make_summer() Season {
	return Season.summer
}
fn make_winter() Season {
	return Season.winter
}
fn seasons_equal(a Season, b Season) bool {
	return a == b
}
fn is_summer(s Season) bool {
	return s == Season.summer
}
