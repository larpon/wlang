// A `$code` declaration is merged into this file's scope. The shadowing error has to name where the
// shadowed declaration came from, `<memory>` for `$code` and the file name for `$load`.
$code '
pub fn add_1(n int) int {
	return n + 1
}
'

fn main() {
	add_1 := 3
	println(add_1)
}
