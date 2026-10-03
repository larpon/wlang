struct Particle {
	x f32
}

fn step_all(arr []&Particle) {
	for i := 0; i < arr.len; i++ {
		arr[i].x = arr[i].x + 0.01
	}
}

fn test_heap_struct_in_array_in_loop() {
	arr := []&Particle{}
	for i := 0; i < 50; i++ {
		p := &Particle{x: f32(i)}
		arr << p
	}
	for f := 0; f < 100; f++ {
		step_all(arr)
	}
	assert arr[0].x > 0.99
	assert arr[0].x < 1.01
	assert arr[49].x > 49.99
	assert arr[49].x < 50.01
}
