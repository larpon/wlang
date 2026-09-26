$import mem
$import './test_modules/mapoptdef' as mapoptdef
$import './test_modules/mapoptuse' as mapoptuse

fn main() {
	al := mem.default_allocator()
	g := mapoptuse.Gen{
		reg: mapoptdef.new_registry(al)
	}
	println(g.lookup(1))
	println(g.lookup(2))
	g.reg.free(al)
}
