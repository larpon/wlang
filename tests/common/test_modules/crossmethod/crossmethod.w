$import time

pub struct Widget {
	n int
}

pub fn (w Widget) reveal() int {
	time.sleep(time.millisecond * 0)
	return w.n + 6
}
