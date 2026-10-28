// w:fmt off
fn can_error() !int {
	return 5
}
fn main() {
	if x := can_error() {
		y := x
	}
}
