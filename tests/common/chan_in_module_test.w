$import './test_modules/chanmod' as chanmod

fn test_chan_or_in_module() {
	assert chanmod.sum([1, 2, 3]) == 6
	assert chanmod.sum([]int{}) == 0
}

fn test_chan_if_guard_in_module() {
	assert chanmod.first([4, 5]) == 4
	assert chanmod.first([]int{}) == 0
}
