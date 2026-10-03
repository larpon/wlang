$import mem

fn test_imported_module_enum_type() {
	m :: mem.AllocatorMode.alloc
	if m == mem.AllocatorMode.alloc {
		println('alloc')
	}
}
