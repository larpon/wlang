$code 'c_merged_len :: 4'

fn f() [c_merged_len]u8 {
	out := [4]u8{}
	out[3] = u8(8)
	return out
}

baked :: $run f()

fn main() {
	assert f()[3] == u8(8)
	assert baked.len == 4
	assert baked[3] == u8(8)
}
