fn num() int {
	ret := 10
	defer {
		println('defer fired, mutating ret to 20')
		ret = 20
	}
	print('return statement reached, ret == ')
	println(ret)
	return ret
}

fn main() {
	r := num()
	print('caller got: ')
	println(r)
}
