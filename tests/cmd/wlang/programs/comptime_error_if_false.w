debug :: false

fn main() {
	$if debug {
		$error('this error should not fire')
	}
	println('runtime output')
}
