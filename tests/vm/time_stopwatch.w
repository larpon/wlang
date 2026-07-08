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
	assert e_paused >= e_before // frozen: the 2nd nap did not count
	sw2.start()
	time.sleep(10 * time.millisecond)
	e_resumed := sw2.elapsed().milliseconds()
	assert e_resumed >= e_paused + 8 // resumed: the 3rd nap counts

	// TODO: `time.unit * N`, not V's `N * time.unit`
	// an untyped int literal on the left of `*` forces 32-bit math in W, which overflows for the larger spans...
	assert time.Duration(time.microsecond * 1 + time.nanosecond * 7).nanoseconds() == 1007
	assert time.Duration(time.nanosecond * 1500).microseconds() == 1
	assert time.Duration(time.millisecond * 2).milliseconds() == 2
	assert time.Duration(time.nanosecond * 999).nanoseconds() == 999
	assert time.Duration(time.second * 1).seconds() == 1.0

	assert time.Duration(time.nanosecond * 1).string() == '1ns'
	assert time.Duration(time.nanosecond * 999).string() == '999ns'
	assert time.Duration(time.nanosecond * 1000).string() == '1.000us'
	assert time.Duration(time.microsecond * 999).string() == '999.000us'
	assert time.Duration(time.microsecond * 1000).string() == '1.000ms'
	assert time.Duration(time.second * 1).string() == '1.000s'
	assert time.Duration(time.second * 999).string() == '16:39.000'
	assert time.Duration(time.minute * 1).string() == '1:00.000'
	assert time.Duration(time.minute * 999).string() == '16:39:00'
	assert time.Duration(time.hour * 1).string() == '1:00:00'
	assert time.Duration(time.microsecond * 1 + time.nanosecond * 7).string() == '1.007us'
	assert time.Duration(time.second * 1 + time.millisecond * 5).string() == '1.005s'
	assert time.Duration(time.hour * 1 + time.second * 5).string() == '1:00:05'
	assert time.Duration(time.hour * 168 + time.minute * 5 + time.second * 7).string() == '168:05:07'

	// TODO: when []string.join is fixed:
	// assert time.Duration(time.nanosecond * 1).debug() == 'Duration: 1ns'
	// assert time.Duration(time.hour * 169 + time.minute * 5 + time.second * 7).debug() == 'Duration: 7days, 1h, 5m, 7s'
}
