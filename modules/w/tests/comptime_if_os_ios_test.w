$test {
	backends: c // transpiles a program for `-os ios`, too slow for the VM
}

$import w
$import w.code

c_program :: '\$import os

fn main() {
	os_branch :: \$if @os.ios { \'ios_branch\' } \$else \$if @os.macos { \'macos_branch\' } \$else { \'other_branch\' }
	darwin_branch :: \$if @os.macos || @os.ios { \'darwin_branch\' } \$else { \'not_darwin_branch\' }
	arch_branch :: \$if @arch.arm64 { \'arm64_branch\' } \$else { \'other_arch_branch\' }
	\$if @os.linux {
		println(\'linux_branch\')
	}
	println(\'\${os_branch} \${darwin_branch} \${arch_branch} \${os.user_os()} \${os.stdout() != nil}\')
}
'

// transpile_for_ios returns the C source of `c_program` transpiled with `-os ios -arch arm64`.
fn transpile_for_ios() string {
	a := context.temp_allocator
	defines := #[string]string{@allocator: a}
	defines[w.c_target_os_define] = w.c_os_ios
	defines[w.c_target_arch_define] = w.c_arch_arm64
	res := code.transpile_c(
		input:     w.Input{
			source: c_program
			type:   .code
		}
		defines:   defines
		allocator: a
	) or { panic(err.msg()) }
	return res.source
}

fn test_comptime_if_os_ios_branches() {
	source := transpile_for_ios()
	assert source.contains('"ios_branch"')
	assert !source.contains('macos_branch')
	assert !source.contains('other_branch')
	assert !source.contains('linux_branch')
	assert source.contains('"darwin_branch"')
	assert source.contains('"arm64_branch"')
}

fn test_comptime_if_os_ios_darwin_libc() {
	source := transpile_for_ios()
	assert source.contains('W_STR("ios", 3)')
	assert source.contains('__stdoutp')
}
