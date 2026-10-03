assert 'ab'.repeat(3) == 'ababab'
assert 'x'.repeat(5) == 'xxxxx'

// count == 1 returns a clone of the original
assert 'hello'.repeat(1) == 'hello'

// count <= 0 returns an empty string
assert 'ab'.repeat(0) == ''
assert 'ab'.repeat(-2) == ''
assert 'ab'.repeat(0).len == 0
