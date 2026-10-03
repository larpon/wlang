c_loaded_len :: 4
c_loaded_w :: 2
c_loaded_h :: 3

fn loaded_buf() [c_loaded_len]u8 {
	out := [c_loaded_len]u8{}
	out[3] = u8(9)
	return out
}

fn loaded_grid() [c_loaded_w * c_loaded_h]u8 {
	out := [c_loaded_w * c_loaded_h]u8{}
	out[5] = u8(7)
	return out
}
