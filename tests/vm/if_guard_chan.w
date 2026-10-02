fn test_chan_pop() {
	res := []f64{cap: 3}
	ch := chan f64{cap: 10}
	ch <- 6.75
	ch <- -3.25
	ch.close()
	for _ in 0..3 {
		if x := <-ch {
			res << x
		} else {
			res << -37.5
		}
	}
	assert res == [6.75, -3.25, -37.5]
}

fn test_chan_pop_empty() {
	ch := chan f64{cap: 10}
	ch <- 6.75
	ch <- -3.25
	ch.close()
	for i in 0..3 {
		if _ := <-ch {
			assert i < 2
		} else {
			assert i == 2
		}
	}
}

fn main() {
	test_chan_pop()
	test_chan_pop_empty()
}
