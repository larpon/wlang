struct Foo {}

fn main() {
	f :&Foo: nil
	assert f == nil
	g :&int: nil
	assert g == nil
}
