struct ChanIter.<$T> {
	item chan $T
}

fn new_chan_iter(ch chan $T) ChanIter.<$T> {
	return ChanIter.<$T>{
		item: ch
	}
}

fn same_chan(x $T) $T {
	return x
}

fn test_explicit_poly_call_with_chan_arg() {
	ch := chan int{cap: 1}
	iter :: new_chan_iter.<int>(ch)
	iter.item <- 1
	assert <-iter.item == 1
}

fn test_inferred_poly_call_with_chan_arg() {
	ch := chan int{cap: 1}
	c2 :: same_chan(ch)
	c2 <- 5
	assert <-c2 == 5
}
