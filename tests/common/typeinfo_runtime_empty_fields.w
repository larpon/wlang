struct Pt {
	x int
	y int
}

fn main() {
	ti := $typeof(Pt)
	assert ti.fields.len == 0
	assert ti.variants.len == 0
	f := ti.fields
	f << FieldInfo{
		name: 'z'
	}
	assert f.len == 1
	assert f[0].name == 'z'
}
