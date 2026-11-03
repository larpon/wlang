$import '../../common/test_modules/accessmod' as accessmod

fn main() {
	b := accessmod.make_box(7)
	_ = b.peek()
}
