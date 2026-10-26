// TODO: retry: 3 (like `$test { retry: 3 }`, `tests/c/c_test.w` has no retries)
$import async.sync
$import time

fn do_rec_i64(ch &sync.Channel) {
	sum := i64(0)
	for i in 0..300 {
		if i == 200 {
			ch.close()
		}
		a := i64(0)
		if ch.pop(&a) {
			sum += a
		}
	}
	assert sum == 200 * (200 - 1) / 2
}

fn do_send_int(ch &sync.Channel) {
	for i in 0..300 {
		ch.push(&i)
	}
	ch.close()
}

fn do_send_u8(ch &sync.Channel) {
	for i in 0..300 {
		ii := u8(i)
		ch.push(&ii)
	}
	ch.close()
}

fn do_send_i64(ch &sync.Channel) {
	for i in 0..300 {
		ii := i64(i)
		ch.push(&ii)
	}
	ch.close()
}

fn test_select() {
	chi := sync.new_channel.<int>(0)
	chl := sync.new_channel.<i64>(1)
	chb := sync.new_channel.<u8>(10)
	recch := sync.new_channel.<i64>(0)
	spawn do_rec_i64(recch)
	spawn do_send_int(chi)
	spawn do_send_u8(chb)
	spawn do_send_i64(chl)
	channels := [chi, recch, chl, chb]
	directions := [sync.Direction.pop, .push, .pop, .pop]
	sum := i64(0)
	rl := i64(0)
	ri := int(0)
	rb := u8(0)
	sl := i64(0)
	objs := [&void(&ri), &sl, &rl, &rb]
	for j in 0..1101 {
		idx := sync.channel_select(channels, directions, objs, time.infinite)
		match idx {
			0 {
				sum += ri
			}
			1 {
				sl++
			}
			2 {
				sum += rl
			}
			3 {
				sum += rb
			}
			-2 {
				// channel was closed - last item
				assert j == 1100
			}
			else {
				println('got ${idx} (timeout)')
				assert false
			}
		}
		if j == 1100 {
			// check also in other direction
			assert idx == -2
		}
	}
	// Use Gauß' formula for the first 2 contributions
	// the 3rd contribution is `byte` and must be seen modulo 256
	expected_sum := 2 * (300 * (300 - 1) / 2) + 256 * (256 - 1) / 2 + 44 * (44 - 1) / 2
	assert sum == expected_sum
}

fn main() {
	test_select()
}
