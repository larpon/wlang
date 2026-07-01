debug :: true

fn main() {
	$if debug {
		$error('debug mode triggers a compile error')
	}
	println('runtime output')
}
