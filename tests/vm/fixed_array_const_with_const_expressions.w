gg :: 3
fab :: [5]int{1 + 1, 2 - 1, 0 + 3, 4 + gg, 5}
assert fab.len == 5
assert fab[0] == 2
assert fab[1] == 1
assert fab[2] == 3
assert fab[3] == 7
assert fab[4] == 5
