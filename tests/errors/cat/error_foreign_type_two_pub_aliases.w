$import '../../common/test_modules/dupaliasmod' as dupaliasmod

fn main() {
	d :dupaliasmod.Div: dupaliasmod.Div{quot: 1, rem: 2}
	println(d.quot)
}
