$import os

fn main() {
	os.setenv('W_OS_ENVIRON_TEST', 'yes', true)
	env := os.environ()
	assert env.len > 0
	assert env['W_OS_ENVIRON_TEST'] == 'yes'
	println('ok')
}
