$import './test_modules/fieldconstmod' as fieldconstmod

fn two() int {
	return fieldconstmod.scaled(2)
}

c_two :: $run two()

fn main() {
	assert c_two == 2000
}
