$import mem

struct Cfg {}

fn (c Cfg) set_mode(m mem.AllocatorMode) int {
	return int(m)
}

fn test_enum_shorthand_method_call() {
	c := Cfg{}
	assert c.set_mode(.alloc) == int(mem.AllocatorMode.alloc)
	assert c.set_mode(.free) == int(mem.AllocatorMode.free)
	assert c.set_mode(.resize) == int(mem.AllocatorMode.resize)
}
