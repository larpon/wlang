// `$error` should stop compile time execution and the `$println` after it must not run.
// Also `$error` message `${...}` should work with `::` constants...
limit :: 10

$println('checking limits')

$if limit < 100 {
	$error('limit ${limit} is too small')
}

$println('never printed')

fn main() {
	println('never runs')
}
