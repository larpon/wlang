$import mem
$import './test_modules/fixedarraymod' as fixedarraymod

fn test_fixed_array_str_module_type() {
	q := fixedarraymod.make_quad()
	assert q.octets.str() == '[127, 0, 0, 1]'
	println('${q}'@temp)
	println('${q.octets}'@temp)

	modes := [2]mem.AllocatorMode{.alloc, .free}
	assert modes.str() == '[.alloc, .free]'
}
