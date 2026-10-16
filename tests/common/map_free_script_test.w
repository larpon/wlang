m := #{1: 10, 2: 20}
assert m.len == 2
assert m[1] == 10
m.free()

s := #{'a': 1, 'b': 2, 'c': 3}
s.delete('b')
assert s.len == 2
s.free()
