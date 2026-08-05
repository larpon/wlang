loaded_port :: u16(27500)

fn print_loaded_port() {
	println('port ${loaded_port}')
}

fn past_cut_off(n u64) bool {
	$if @d.cut_off {
		return f32(n) >= f32(@d.cut_off) * 1000.0
	} $else {
		return false
	}
}
