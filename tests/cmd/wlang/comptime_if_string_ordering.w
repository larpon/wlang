$if 'a' < 'b' && 'ab' > 'a' && 'B' < 'a' && 'a' <= 'a' && 'b' >= 'ab' {
	$println('ordered')
}
$if 'b' < 'a' {
	$println('never')
}

fn main() {
	println('runs')
}
