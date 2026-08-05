$load './loaded_const_in_string_inter.w'

fn main() {
	print_loaded_port()
	println('past cut off: ${past_cut_off(u64(10))}')
}
