alias Ints = []int
alias Four = [4]u8
alias Prices = #[string]f64

struct Point {
	x int
}

fn (p &Point) doubled() int {
	return p.x * 2
}

// has_doubled returns `true` if `T` has method `doubled`.
fn has_doubled(v $T) bool {
	$if $typeof(T).has_method('doubled') {
		return true
	} $else {
		return false
	}
}

fn check_has_doubled(v $T) int
$modify {
	return $typeof(T).has_method('doubled')
} {
	return v.doubled()
}

fn sum_of(xs $T) int
$modify {
	return $typeof(T).is_array_of('int')
} {
	sum := 0
	for x in xs {
		sum += x
	}
	return sum
}

fn price_count(prices $T) int
$modify {
	ti := $typeof(T)
	return ti.is_map_of('string', 'f64')
} {
	return prices.len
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
	if ti.kind == .pointer {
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
	assert pti.kind == .pointer
	assert pti.elem.name == 'Point'
	assert pti.elem.kind == .struct
	assert pti.elem.size == $sizeof(Point)
	assert pti.is_ref_to('Point')
	assert !pti.is_ref_to('int')
	assert !pti.is_array_of('Point')

	// non-pointer types have "unknown" (`.void`) `elem`
	iti := $typeof(int)
	assert iti.elem.kind == .void
	assert iti.elem.is_unknown()
	assert !iti.is_ref_to('int')
	assert !pti.elem.is_unknown()
	sti := $typeof(Point)
	assert sti.elem.is_unknown()
	assert sti.key.is_unknown()

	// array/fixed array/map info via aliases
	ati := $typeof(Ints)
	assert ati.kind == .array
	assert ati.elem.name == 'int'
	assert ati.elem.kind == .primitive
	assert ati.is_array_of('int')
	assert !ati.is_array_of('u8')

	fti := $typeof(Four)
	assert fti.kind == .fixed_array
	assert fti.length == 4
	assert fti.elem.name == 'u8'

	mti := $typeof(Prices)
	assert mti.kind == .map
	assert mti.key.name == 'string'
	assert mti.value.name == 'f64'
	assert mti.is_map_of('string', 'f64')
	assert !mti.is_map_of('string', 'int')
	assert !ati.is_map_of('string', 'f64')

	// self referencing type has field's pointer `elem` unknown
	nti := $typeof(Node)
	assert nti.kind == .struct
	rnti := $typeof(&Node)
	assert rnti.is_ref_to('Node')

	// infos via poly `$T`
	p := Point{x: 1}
	rp := &Point{x: 2}
	xs := [1, 2, 3]
	assert kind_of(rp) == .pointer
	assert pointee_name(rp) == 'Point'
	assert pointee_name(p) == ''
	assert elem_name(xs) == 'int'
	assert wants_point_ref(rp)

	// poly `$T` methods checked/evaluated at compile time
	assert has_doubled(p)
	assert has_doubled(rp)
	assert !has_doubled(xs)
	assert !has_doubled(1)
	assert check_has_doubled(p) == 2
	assert $typeof(Point).has_method('doubled')
	assert !$typeof(Point).has_method('tripled')
	assert $typeof(&Point).has_method('doubled')
	assert !$typeof(int).has_method('doubled')
	assert sum_of(xs) == 6
	prices := Prices{}
	prices['a'] = 1.5
	assert price_count(prices) == 1

	// `$for` expose `f.type.elem`
	$for f in $typeof(SubInfoFields).fields {
		println('${f.name}: ${f.type.name} elem=${f.type.elem.name} elem_kind=${f.type.elem.kind.str()}')
	}

	// ... self referencing field is empty elem
	$for f in $typeof(Node).fields {
		println('${f.name}: ${f.type.name} elem=${f.type.elem.name} elem_kind=${f.type.elem.kind.str()}')
	}
}
