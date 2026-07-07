$import os

struct Widget {
	n int
}

fn (w Widget) reveal() int {
	os.sleep_ms(0)
	return w.n + 6
}
