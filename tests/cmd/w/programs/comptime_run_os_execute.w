$import os

fn exe() string {
	res := os.execute('echo hello')
	return res.output
}

fn main() {
	out :: $run exe()
	print(out)
	assert out == 'hello\n'
}
