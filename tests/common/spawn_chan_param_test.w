fn name(c chan int) string {
	return 'x'
}

fn test_spawn_chan_param_wait_value() {
	ch := chan int{cap: 1}
	res :: (spawn name(ch)).wait()
	assert res == 'x'
	t := spawn name(ch)
	assert '${t.wait()}' == 'x'
}
