assert [1, 2, 3][0] == 1
assert [1 + 2, 3 * 4, 5 + 6][2] == 11
assert [1, 2, 3][1] == 2
assert [1, 2, 3][0 + 2] == 3
assert [[1, 1, 1]][0][0] == 1
// TODO: should be checked as errors
// [][0]
// [1, 2, 3][99]
// [1][-1]
assert #{1: 1, 2: 2}[1] == 1
assert #{1: 1, 2: 2}[2] == 2
assert #{1: 2}[2 - 1] == 2
assert #{1: 1}[0] == 0
k := 'o'
assert #{'one': 1, 'two': 2, 'three': 3}['${k}ne'] == 1
