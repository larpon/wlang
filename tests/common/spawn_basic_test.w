fn add(a int, b int) int {
	return a + b
}

fn test_spawn_basic() {
	t := spawn add(1, 2)
	assert t.wait() == 3

	t2 :thread int: spawn add(20, 22)
	assert t2.wait() == 42
}
