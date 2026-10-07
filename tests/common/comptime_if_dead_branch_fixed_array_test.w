$if @os.windows {
	dead :: [2]u8{1, 2, 3} // TODO: needs fixing on Windows ...
} $else {
	live :: [3]u8{1, 2, 3}
}

fn test_dead_branch_fixed_array() {
	$if !@os.windows {
		assert live[2] == u8(3)
	}
}
