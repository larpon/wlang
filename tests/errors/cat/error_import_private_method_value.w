$import '../../common/test_modules/accessmod' as accessmod

fn main() {
	peek := accessmod.Box.peek
	b := accessmod.make_box(7)
	_ = peek(&b)
}
