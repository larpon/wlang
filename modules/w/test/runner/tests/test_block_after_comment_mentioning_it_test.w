// The runner must read the block below, not the `$test {}` in this comment line.
$test {
	w_flags: -d x=1
}

fn test_block_after_comment_mentioning_it() {
	assert @d.x == 1
}
