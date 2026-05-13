struct A { x f32; y f32 }
struct B { x f32; y f32 }

fn poke_a(arr []A) {
	for i := 0; i < arr.len; i++ {
		arr[i].y = arr[i].y + 1.0
	}
}

fn main() {
	a := []A{}
	for i := 0; i < 200; i++ { a << A{} }
	b := []B{}
	for i := 0; i < 80; i++ { b << B{} }
	for f := 0; f < 50; f++ { poke_a(a) }
	assert a[0].y == 50.0
	assert a[199].y == 50.0
}
