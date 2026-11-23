$test {
	os: linux
}

$import dl

@[c_abi]
alias IntFn = fn (x int) int

@[c_abi]
alias StrlenFn = fn (s &char) usize

@[c_abi]
alias PowFn = fn (x f64, y f64) f64

@[c_abi]
alias GetpidFn = fn () i32

@[c_abi]
alias SrandFn = fn (seed u32)

struct LibcFns {
	abs    IntFn
	strlen StrlenFn
}

fn libc_sym(name string) &void {
	return dl.sym(dl.open('libc.so.6', dl.c_rtld_now), name)
}

fn abs_fn() IntFn {
	return IntFn(libc_sym('abs'))
}

fn negate(x int) int {
	return -x
}

fn test_c_fn_pointer_local() {
	f := IntFn(libc_sym('abs'))
	assert f(-5) == 5
	assert f(-2147483647) == 2147483647
	getpid := GetpidFn(libc_sym('getpid'))
	assert getpid() > 0
	srand := SrandFn(libc_sym('srand'))
	srand(1)
}

fn test_c_fn_pointer_floats() {
	pow := PowFn(dl.sym(dl.open('libm.so.6', dl.c_rtld_now), 'pow'))
	assert pow(2.0, 10.0) == 1024.0
}

fn test_c_fn_pointer_struct_fields() {
	fns := LibcFns{
		abs:    IntFn(libc_sym('abs'))
		strlen: StrlenFn(libc_sym('strlen'))
	}
	assert fns.abs(-7) == 7
	assert fns.strlen(c'hello') == 5
}

fn test_c_fn_pointer_table() {
	// a C fn table like `JNIEnv`
	words := [3]usize{usize(libc_sym('abs')), usize(libc_sym('toupper')), 0}
	table := &IntFn(&words[0])
	assert table[0](-3) == 3
	assert table[1](`a`) == `A`
	fns := [2]IntFn{table[1], table[0]}
	assert fns[0](`b`) == `B`
	assert fns[1](-4) == 4
}

fn test_c_fn_pointer_returned_and_cast() {
	assert abs_fn()(-11) == 11
	assert IntFn(libc_sym('abs'))(-9) == 9
	assert &void(abs_fn()) == libc_sym('abs')
	none_fn := IntFn(nil)
	assert none_fn == nil
}

fn test_c_fn_pointer_of_w_fn() {
	f := IntFn(&void(negate))
	assert f(4) == -4
}
