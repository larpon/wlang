$import '../mapoptdef' as mapoptdef

pub struct Gen {
	reg &mapoptdef.Registry = nil
}

pub fn (g &Gen) lookup(id int) int {
	if v := g.reg.tables.get('a', id) {
		return v
	}
	return -1
}
