// we test here a module "extending"/using the `$foreign libc` declared in builtin
fn c_abs(x i32) i32 $foreign libc 'abs'

pub fn abs_of(x int) int {
	return int(c_abs(i32(x)))
}
