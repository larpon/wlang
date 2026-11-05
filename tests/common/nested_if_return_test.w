struct Message {
	prio bool
}

struct Throttler.<$T> {
	max_wait           int
	wait_counter       int
	low_prio_requests  []$T
	high_prio_requests []$T
}

fn new_throttler(max_wait int) Throttler.<$T> {
	return Throttler.<$T>{
		max_wait:           max_wait
		wait_counter:       0
		low_prio_requests:  []$T{len: 1, init: T{}}
		high_prio_requests: []$T{len: 1, init: T{}}
	}
}

fn pop(t &Throttler.<$T>) ?$T {
	if t.wait_counter <= t.max_wait {
		return if t.high_prio_requests.len > 10 {
			t.high_prio_requests.pop()
		} else {
			t.wait_counter = 0
			if t.low_prio_requests.len > 0 {
				t.low_prio_requests.pop()
			} else {
				none
			}
		}
	} else {
		return none
	}
}

fn test_nested_if_return() {
	c :: chan Message{}
	throttler := new_throttler.<Message>(10)
	msg := pop(&throttler) or { return }
	assert msg.str() == 'Message {\n  prio: false\n}'
}
