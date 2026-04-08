debug :: false

fn main() {
	$if debug {
		$println('debug mode is on')
	}
	println('runtime output')
}
