fn take(p &&int) {}

fn main() {
	x := 1
	take(&x)
}
