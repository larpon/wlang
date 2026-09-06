// a missing `-d` define evaluates to `false`, comparing it to a string is a compile error
$if @d.some_backend == 'gl' {
	$println('never')
}

fn main() {
	println('never runs')
}
