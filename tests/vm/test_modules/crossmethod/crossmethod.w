$import os

pub struct Widget {
	n int
}

pub fn (w Widget) reveal() int {
	os.sleep_ms(0)
	return w.n + 6
}
