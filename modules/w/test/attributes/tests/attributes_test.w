$import w.test.attributes

fn check_error(text string) string {
	attributes.check_test_block_attributes(text, context.temp_allocator) or { return err.msg() }
	return ''
}

fn test_valid() {
	assert check_error('backends: vm, c\nw_flags: -d x=1\nos: linux\nretry: 3\nskip: why\ncompare: true') == ''
	assert check_error('// only a comment\n\nbackends: c // trailing') == ''
	assert check_error('') == ''
}

fn test_errors() {
	assert check_error('backends c') == 'expected `key: value` in `\x24test {}`, got `backends c`'
	assert check_error('backend: c') == 'unknown `\x24test {}` key `backend`, use one of backends, w_flags, os, retry, skip, compare'
	assert check_error('retry: 1\nretry: 2') == 'duplicate `\x24test {}` key `retry`'
	assert check_error('backends:') == '`\x24test {}` key `backends` expects `vm`, `c` and/or `jit`'
	assert check_error('backends: vm js') == 'unknown backend `js` in `\x24test {}` key `backends`, use `vm`, `c` and/or `jit`'
	assert check_error('retry: -1') == '`\x24test {}` key `retry` expects a non-negative integer, got `-1`'
	assert check_error('compare: no') == '`\x24test {}` key `compare` expects `true` or `false`, got `no`'
}

fn test_strip_test_block_comment() {
	a := context.temp_allocator
	assert attributes.strip_test_block_comment('// all', a) == ''
	assert attributes.strip_test_block_comment('k: v // c', a) == 'k: v '
	assert attributes.strip_test_block_comment('k: v\t// c', a) == 'k: v\t'
	assert attributes.strip_test_block_comment('k: http://x', a) == 'k: http://x'
	assert attributes.strip_test_block_comment('k: "a //b" // c', a) == 'k: "a //b" '
	assert attributes.strip_test_block_comment("k: 'a //b'", a) == "k: 'a //b'"
}
