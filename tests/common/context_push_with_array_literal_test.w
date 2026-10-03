fn test_context_push_with_array_literal() {
	context.user_index = 1
	push_context {
		arr := [10, 20, 30]
		arr << 40
		assert arr.len == 4
		last := arr.pop()
		assert last == 40
		arr.delete(0)
		arr.insert(0, 99)
		s := 0
		for v in arr {
			s += v
		}
		assert s == 99 + 20 + 30

		empty := []int{}
		assert empty.len == 0
		context.user_index = 2
		assert context.user_index == 2
	}
	assert context.user_index == 1
}
