struct Particle {
	x        f32
	y        f32
	vx       f32
	vy       f32
	life     f32
	max_life f32
	size     f32
	cr       u8
	cg       u8
	cb       u8
}

fn check(arr []Particle) {
	for i := 0; i < arr.len; i++ {
		assert arr[i].life == 0.0
		assert arr[i].max_life == 0.0
		assert arr[i].size == 0.0
		assert arr[i].cr == u8(0)
		assert arr[i].cg == u8(0)
		assert arr[i].cb == u8(0)
	}
}

fn test_struct_in_array_with_many_fields() {
	arr := []Particle{}
	// TODO: this is a quite slow test for the VM:
	// for i := 0; i < 256; i++ {
	// 	arr << Particle{}
	// }
	// for f := 0; f < 2000; f++ {
	// 	check(arr)
	// }
	for i := 0; i < 128; i++ {
		arr << Particle{}
	}
	for f := 0; f < 800; f++ {
		check(arr)
	}
}
