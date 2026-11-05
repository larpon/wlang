$import time

fn millis(n int) time.Duration {
	return time.Duration(i64(n) * i64(time.millisecond))
}

fn opt_millis(n int) ?time.Duration {
	return time.Duration(i64(n) * i64(time.millisecond))
}

fn test_return_module_alias_type() {
	ch :: chan int{cap: 1}
	ch <- 2
	n := <-ch
	assert i64(millis(n)) == 2000000
	assert i64(opt_millis(n) or { 0 }) == 2000000
}
