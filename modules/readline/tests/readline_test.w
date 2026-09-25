// TODO: also list/check `Readline.methods` via `$for` missing in W reflection fields
$import readline

fn test_struct_readline() {
	r := readline.Readline{}
	assert !r.is_raw
	// not in raw mode, restoring the terminal state is a no-op
	r.disable_raw_mode()
	assert !r.is_raw
}

fn main() {
	test_struct_readline()
}
