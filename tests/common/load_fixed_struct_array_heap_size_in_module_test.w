$import mem
$import './test_modules/loadfixedstructmod' as tbl

struct AllocSizes {
	last u64
}

fn record_alloc_size(user_data &void, mode mem.AllocatorMode, size u64, old_size u64, ptr &void) &void {
	s := &AllocSizes(user_data)
	return match mode {
		.alloc {
			s.last = size
			mem.malloc(usize(size))
		}
		.resize {
			mem.realloc(ptr, usize(size))
		}
		.free {
			mem.free(ptr)
			nil
		}
		.reset {
			nil
		}
	}
}

fn test_heap_size_of_loaded_struct_with_const_sized_fixed_struct_array() {
	sz := AllocSizes{}
	a :: mem.make_allocator(on_alloc: record_alloc_size, user_data: &sz)
	t := tbl.new_table(a)
	assert sz.last == u64(36)
	t.pairs[tbl.c_pairs - 1] = tbl.Pair{
		a: 1
		b: 2
	}
	assert t.pairs[3].b == 2
	a.free(&void(t))
}
