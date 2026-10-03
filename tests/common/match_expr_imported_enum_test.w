$import mem

fn default_allocator_proc(user_data &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
	return match mode {
		.alloc {
			nil
		}
		.resize {
			nil
		}
		.free {
			nil
		}
		.reset {
			nil
		}
	}
}

fn test_match_expr_imported_enum() {
	default_allocator_proc(nil, .free, 0, nil)
}
