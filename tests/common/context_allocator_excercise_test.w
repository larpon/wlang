$import mem

fn tracking_proc(user_data &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
	cnt :: &u8(user_data)
	if cnt != nil {
		cnt[0] = cnt[0] + 1
	}
	if mode == mem.AllocatorMode.alloc {
		return mem.malloc(usize(size))
	}
	if mode == mem.AllocatorMode.resize {
		return mem.realloc(ptr, usize(size))
	}
	// .free
	mem.free(ptr)
	return nil
}

fn test_context_allocator_excercise() {
	// 1-byte counter allocated via raw libc
	counter := mem.malloc(1)
	counter[0] = 0

	warmup :: 'hello world'.substr(0, 5)
	assert counter[0] == 0

	push_context {
		context.@allocator = mem.make_allocator(on_alloc: tracking_proc, user_data: counter)
		assert context.@allocator.on_alloc != nil

		s :: 'the quick brown fox'.substr(4, 9) // 'quick'
		after_string :: counter[0]
		assert after_string >= 1

		arr := []int{}
		arr << 1
		arr << 2
		arr << 3
		arr << 4
		arr << 5

		assert counter[0] > after_string
	}

	before :: counter[0]
	more :: 'after restore'.substr(0, 5)
	assert counter[0] == before

	mem.free(counter)
}
