n := 42
assert '${n.str()}' == '42'

s := 'hello'
assert '${s.substr(0, 2)}' == 'he'
assert '${s.to_upper()}' == 'HELLO'

assert '${s.len} ${s.is_empty()}' == '5 false'
