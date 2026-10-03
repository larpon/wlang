$import mem

fn test_imported_module_enum_type_shorthand() {
	m :: mem.AllocatorMode.alloc
	if m == .alloc {
		println('alloc')
	}
}
