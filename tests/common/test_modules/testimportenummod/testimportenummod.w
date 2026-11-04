pub enum Season {
	spring
	summer
	autumn
	winter
}

pub fn (s Season) is_warm() bool {
	return s == .spring || s == .summer
}

pub fn make_summer() Season {
	return .summer
}

pub fn make_winter() Season {
	return .winter
}

pub fn seasons_equal(a Season, b Season) bool {
	return a == b
}

pub fn is_summer(s Season) bool {
	return s == .summer
}
