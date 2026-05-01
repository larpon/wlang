fn seconds_to_frames(s f32) int {
	return s * 60
}

fn main() {
	println(seconds_to_frames(10.0))
}
