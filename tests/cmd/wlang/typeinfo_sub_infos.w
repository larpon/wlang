alias Ints = []int
alias Four = [4]u8
alias Prices = #[string]f64

struct Point {
	x int
}

struct Node {
	next &Node
}

struct SubInfoFields {
	p  &Point
	xs []int
	n  int
}

fn kind_of(v $T) TypeInfoKind {
	ti := $typeof(T)
	return ti.kind
}

fn pointee_name(v $T) string {
	ti := $typeof(T)
	if ti.kind == TypeInfoKind.pointer {
		return ti.elem.name
	}
	return ''
}

fn elem_name(v $T) string {
	ti := $typeof(T)
	return ti.elem.name
}

fn wants_point_ref(v $T) bool
$modify {
	ti := $typeof(T)
	return ti.is_ref_to('Point')
} {
	return true
}

fn main() {
	// pointer info `$typeof(&T)`
	pti := $typeof(&Point)
	assert pti.kind == TypeInfoKind.pointer
	assert pti.elem.name == 'Point'
	assert pti.elem.kind == TypeInfoKind.struct
	assert pti.elem.size == $sizeof(Point)
	assert pti.is_ref_to('Point')
	assert !pti.is_ref_to('int')
	assert !pti.is_array_of('Point')

	// non-pointer types have "unknown" (`.void`) `elem`
	iti := $typeof(int)
	assert iti.elem.kind == TypeInfoKind.void
	assert iti.elem.is_unknown()
	assert !iti.is_ref_to('int')
	assert !pti.elem.is_unknown()
	sti := $typeof(Point)
	assert sti.elem.is_unknown()
	assert sti.key.is_unknown()

	// array/fixed array/map info via aliases
	ati := $typeof(Ints)
	assert ati.kind == TypeInfoKind.array
	assert ati.elem.name == 'int'
	assert ati.elem.kind == TypeInfoKind.primitive
	assert ati.is_array_of('int')
	assert !ati.is_array_of('u8')

	fti := $typeof(Four)
	assert fti.kind == TypeInfoKind.fixed_array
	assert fti.length == 4
	assert fti.elem.name == 'u8'

	mti := $typeof(Prices)
	assert mti.kind == TypeInfoKind.map
	assert mti.key.name == 'string'
	assert mti.value.name == 'f64'
	assert mti.is_map_of('string', 'f64')
	assert !mti.is_map_of('string', 'int')
	assert !ati.is_map_of('string', 'f64')

	// self referencing type has field's pointer `elem` unknown
	nti := $typeof(Node)
	assert nti.kind == TypeInfoKind.struct
	rnti := $typeof(&Node)
	assert rnti.is_ref_to('Node')

	// infos via poly `$T`
	p := Point{x: 1}
	rp := &Point{x: 2}
	xs := [1, 2, 3]
	assert kind_of(rp) == TypeInfoKind.pointer
	assert pointee_name(rp) == 'Point'
	assert pointee_name(p) == ''
	assert elem_name(xs) == 'int'
	assert wants_point_ref(rp)

	// `$for` expose `f.type.elem`
	$for f in $typeof(SubInfoFields).fields {
		println('${f.name}: ${f.type.name} elem=${f.type.elem.name} elem_kind=${f.type.elem.kind.str()}')
	}

	// ... self referencing field is empty elem
	$for f in $typeof(Node).fields {
		println('${f.name}: ${f.type.name} elem=${f.type.elem.name} elem_kind=${f.type.elem.kind.str()}')
	}
}
