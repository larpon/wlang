$import './test_modules/polyfieldmod' as polyfieldmod

fn test_chan_field_in_module_struct() {
	m := polyfieldmod.new_mailbox()
	m.c <- 1
	m.c <- 2
	assert <-m.c == 1
	assert <-m.c == 2
	assert m.c.cap == 2
}

fn test_poly_type_field_in_module_struct() {
	m := polyfieldmod.new_mailbox()
	assert m.box.v == 7
	assert m.box.get() == 7
}
