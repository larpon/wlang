$import mem
$import net

struct LiveBlocks {
	live i64
}

fn count_proc(user_data &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
	c := &LiveBlocks(user_data)
	return match mode {
		.alloc {
			c.live = c.live + i64(1)
			mem.malloc(usize(size))
		}
		.resize {
			if ptr == nil {
				c.live = c.live + i64(1)
			}
			mem.realloc(ptr, usize(size))
		}
		.free {
			if ptr != nil {
				c.live = c.live - i64(1)
			}
			mem.free(ptr)
			nil
		}
		.reset {
			nil
		}
	}
}

fn test_parse_endpoint_with_port_frees_its_parts() {
	blocks := LiveBlocks{}
	a :: mem.make_allocator(on_alloc: count_proc, user_data: &blocks)
	addr := net.parse_endpoint('127.0.0.1:9001', u16(80), a) or { panic('parse failed') }
	assert addr.port == u16(9001)
	assert blocks.live == i64(0)
}

fn test_parse_endpoint_with_empty_port_frees_its_parts() {
	blocks := LiveBlocks{}
	a :: mem.make_allocator(on_alloc: count_proc, user_data: &blocks)
	addr := net.parse_endpoint('127.0.0.1:', u16(80), a) or { panic('parse failed') }
	assert addr.port == u16(80)
	assert blocks.live == i64(0)
}

fn test_parse_endpoint_errors_free_its_parts() {
	blocks := LiveBlocks{}
	a :: mem.make_allocator(on_alloc: count_proc, user_data: &blocks)
	errors := 0
	_ := net.parse_endpoint('127.0.0.1:70000', u16(80), a) or {
		errors++
		net.Addr{}
	}
	_ := net.parse_endpoint('bad host!:80', u16(80), a) or {
		errors++
		net.Addr{}
	}
	assert errors == 2
	assert blocks.live == i64(0)
}
