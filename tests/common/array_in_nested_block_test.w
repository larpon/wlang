fn test_array_in_nested_block() {
	{
		arr := [10, 20, 30]
		arr << 40
		assert arr.len == 4
		last :: arr.pop()
		assert last == 40
		arr.delete(0)
		arr.insert(0, 99)
		assert arr.len == 3
		s := 0
		for v in arr {
			s += v
		}
		assert s == 99 + 20 + 30
	}
	{
		{
			deep := []int{}
			deep << 1
			deep << 2
			assert deep.len == 2
		}
	}
	push_context {
		pc_arr :: [7, 8, 9]
		assert pc_arr.len == 3
	}
}
