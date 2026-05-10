x :: $if @os.linux {
	$if true {
		42
	} $else {
		24
	}
} $else {
	99
}

fn main() {
	assert x == 42 || x == 99
}
