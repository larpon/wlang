$import '../test_modules/unknownfieldmod' as unknownfieldmod

fn main() {
	r := unknownfieldmod.Rec{
		a: 1
	}
	println(unknownfieldmod.get(r))
}
