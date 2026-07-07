$if @os.linux {
	fn touch() {
		mem.free(nil)
	}

	$import mem
} $else {
	fn touch() {
		println(math.pi.str())
	}

	$import math
}

fn main() {
	touch()
	println('ok')
}
