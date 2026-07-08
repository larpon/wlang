$import time

fn main() {
	sw := time.new_stopwatch()
	time.sleep(1 * time.millisecond)
	assert sw.elapsed().nanoseconds() > 0

	sw2 := time.new_stopwatch()
	time.sleep(10 * time.millisecond)
	e_before := sw2.elapsed().milliseconds()
	assert e_before >= 8
	sw2.pause()
	time.sleep(10 * time.millisecond)
	e_paused := sw2.elapsed().milliseconds()
	assert e_paused >= e_before
	sw2.start()
	time.sleep(10 * time.millisecond)
	e_resumed := sw2.elapsed().milliseconds()
	assert e_resumed >= e_paused + 8

	assert time.Duration(1 * time.microsecond + 7 * time.nanosecond).nanoseconds() == 1007
	assert time.Duration(1500 * time.nanosecond).microseconds() == 1
	assert time.Duration(2 * time.millisecond).milliseconds() == 2
	assert time.Duration(999 * time.nanosecond).nanoseconds() == 999
	assert time.Duration(1 * time.second).seconds() == 1.0
}
