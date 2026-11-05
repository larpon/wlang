fn test_block_scopes_fn_multi_in_loop() {
	for i := 10; i > 0; i-- {
		a :: 1
		{
			b := 2
			{
				c := 3
				println(a + b + c)
				assert a + b + c == 6
			}
		}
		{
			b := 2
			{
				c := 3
				println(a + b + c)
				assert a + b + c == 6
			}
		}
		{
			b := 2
			{
				c := 3
				println(a + b + c)
				assert a + b + c == 6
			}
		}
		{
			b := 2
			{
				c := 3
				println(a + b + c)
				assert a + b + c == 6
			}
		}
		{
			b := 3
			{
				c := 3
				println(a + b + c)
				assert a + b + c == 7
			}
		}
		{
			b := 2
			{
				c := 3
				println(a + b + c)
				assert a + b + c == 6
			}
		}
		{
			b :: 2
			{
				c := 3
				println(a + b + c)
				assert a + b + c == 6
			}
		}
	}
}
