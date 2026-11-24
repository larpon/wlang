struct Aa {
	x f32
	y f32
}

struct Bb {
	x f32
	y f32
}

fn poke_a(arr &[]Aa) {
	for i := 0; i < arr.len; i++ {
		arr[i].y = arr[i].y + 1.0
	}
}

fn test_arrays_with_different_struct_types_used() {
	a := []Aa{}
	for i := 0; i < 200; i++ {
		a << Aa{}
	}
	b := []Bb{}
	for i := 0; i < 80; i++ {
		b << Bb{}
	}
	for f := 0; f < 50; f++ {
		poke_a(&a)
	}
	assert a[0].y == 50.0
	assert a[199].y == 50.0
}
