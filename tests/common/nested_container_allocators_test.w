$import mem

struct AllocCounts {
	allocs int
	frees  int
}

struct Bag {
	items []int
	names #[string]int
}

fn counting_proc(user_data &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
	counts := &AllocCounts(user_data)
	if mode == mem.AllocatorMode.alloc {
		counts.allocs++
		return mem.malloc(usize(size))
	}
	if mode == mem.AllocatorMode.resize {
		return mem.realloc(ptr, usize(size))
	}
	if ptr != nil {
		counts.frees++
	}
	mem.free(ptr)
	return nil
}

fn test_nested_container_allocators() {
	counts := &AllocCounts{}
	al := mem.make_allocator(on_alloc: counting_proc, user_data: counts)

	// empty maps should not allocate anyhting until first write
	m := #[string]int{@allocator: al}
	assert counts.allocs == 0
	m['a'] = 1
	assert counts.allocs > 0
	m.free()
	assert counts.allocs == counts.frees

	mm := #[string]#[string]int{@allocator: al}
	mm['a']['x'] = 1
	outer_and_inner := counts.allocs
	assert mm['missing'].len == 0
	assert mm['a']['y'] == 0
	assert counts.allocs == outer_and_inner

	mm['a']['y'] = 2
	assert mm['a'].len == 2
	for _, inner in mm {
		inner.free()
	}
	mm.free()
	assert counts.allocs == counts.frees

	ma := #[string][]int{@allocator: al}
	ma['k'] << 5
	ma['k'] << 6
	assert ma['k'].len == 2
	before_free := counts.frees
	for _, arr in ma {
		arr.free()
	}
	assert counts.frees > before_free
	ma.free()
	assert counts.allocs == counts.frees

	aa := [][]int{len: 2, @allocator: al}
	aa[0] << 1
	aa[1] << 2
	assert aa[0][0] == 1 && aa[1][0] == 2
	for _, arr in aa {
		arr.free()
	}
	aa.free()
	assert counts.allocs == counts.frees

	bag := &Bag{
		items:      [1, 2]
		names:      #{
			'a': 1
		}
		@allocator: al
	}
	assert bag.items.len == 2 && bag.names['a'] == 1
	bag.items.free()
	bag.names.free()
	al.free(bag)
	assert counts.allocs == counts.frees
	assert counts.allocs > 0

	mem.free(counts)
}
