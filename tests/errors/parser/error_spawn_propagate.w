// w:fmt off
fn may_fail(n int) !int {
	if n < 0 {
		return error('negative')
	}
	return n
}

fn main() {
	t := spawn may_fail(1)!
	println('${t}')
}
