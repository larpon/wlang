$import './test_modules/shadowouter' as shadowouter

fn main() {
	// `shadowouter` is also local inside `shadowvarmod.run` that `shadowouter` imports...
	// TODO: this is confusing behavior... think of solutions...
	assert shadowouter.run_inner() == 7
}
