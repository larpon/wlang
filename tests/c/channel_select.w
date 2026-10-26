$import async.sync
$import os
$import time

// TODO: retry: 3 (like `$test { retry: 3 }`, `tests/c/c_test.w` has no retries)

// ATTENTION! Do not use this file as an example!
// For that, please look at `channel_select_2_test.v` or `channel_select_3_test.v`
// This test case uses the implementation in `sync/channels.v` directly
// in order to test it independently from the support in the core language

fn test_should_run_flaky_test() {
	if (os.getenv('W_TEST_RUN_FLAKY') or { ''.clone(context.@allocator) }) != '1' {
		eprintln('> skipping running flaky test, set W_TEST_RUN_FLAKY to 1, to run it')
		exit(0)
	}
	assert true
}

fn do_rec_i64(ch &sync.Channel) {
	sum := i64(0)
	for _ in 0..300 {
		a := i64(0)
		ch.pop(&a)
		sum += a
	}
	assert sum == 300 * (300 - 1) / 2
}

fn do_send_int(ch &sync.Channel) {
	for i in 0..300 {
		ch.push(&i)
	}
}

fn do_send_u8(ch &sync.Channel) {
	for i in 0..300 {
		ii := u8(i)
		ch.push(&ii)
	}
}

fn do_send_i64(ch &sync.Channel) {
	for i in 0..300 {
		ii := i64(i)
		ch.push(&ii)
	}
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
	for _ in 0..1200 {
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
			else {
				println('got ${idx} (timeout)')
			}
		}
	}
	// Use Gauß' formula for the first 2 contributions
	// the 3rd contribution is `byte` and must be seen modulo 256
	expected_sum := 2 * (300 * (300 - 1) / 2) + 256 * (256 - 1) / 2 + 44 * (44 - 1) / 2
	assert sum == expected_sum
}

fn main() {
	test_should_run_flaky_test()
	test_select()
}
