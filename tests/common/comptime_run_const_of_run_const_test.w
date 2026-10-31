fn to_int(n int) int {
	return n
}

fn half(b int) int {
	return b / 2
}

bpm_wanted :: 120
half_bpm :: $run half(bpm)
bpm :: $run to_int(bpm_wanted)

$println('[compile time] ${bpm} BPM')

fn test_comptime_run_const_of_run_const() {
	assert bpm == 120
	assert half_bpm == 60
}
