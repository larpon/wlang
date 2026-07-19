// `$println` should capture `${...}` of literals and `::` constants at compile time
answer :: 42
label :: 'demo'

$println('comptime says ${label}: ${answer}')

fn main() {
	println('runtime says ${label}: ${answer}')
}
