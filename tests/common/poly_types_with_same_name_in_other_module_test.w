$import './test_modules/polycmpmod' as polycmpmod

// `Pt` and `Color` in this file *deliberately* has a name that is also in `polycmpmod`

struct Pt {
	name string
	flag bool
}

enum Color {
	red
	green
}

pub fn id(v $T) $T {
	return v
}

pub fn variants(v $T) int {
	n := 0
	$for x in $typeof(T).variants {
		n = n + 1
	}
	return n
}

pub fn fields(v $T) int {
	n := 0
	$for f in $typeof(T).fields {
		n = n + 1
	}
	return n
}

fn test_poly_types_with_same_name_in_other_module() {
	local := id(Pt{name: 'hi', flag: true})
	other := id(polycmpmod.Pt{x: 1, y: 2})
	assert local.name == 'hi'
	assert other.x == 1
	assert other.y == 2
	assert fields(Pt{}) == 2
	assert fields(polycmpmod.Pt{}) == 2

	assert variants(Color.green) == 2
	assert variants(polycmpmod.Color.blue) == 3
	assert int(id(Color.green)) == 1
	assert int(id(polycmpmod.Color.blue)) == 2

	arr_local := id([Pt{name: 'a', flag: false}])
	arr_other := id([polycmpmod.Pt{x: 7, y: 8}])
	assert arr_local[0].name == 'a'
	assert arr_other[0].x == 7

	// TODO: `[1]polycmpmod.Pt{...}` does not parse currently...
	fixed_local := id([1]Pt{init: Pt{name: 'f', flag: true}})
	assert fixed_local[0].name == 'f'

	println('${variants(Color.green)} ${variants(polycmpmod.Color.blue)} ${other.x}')
}
