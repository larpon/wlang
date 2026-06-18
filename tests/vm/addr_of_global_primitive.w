g := 2
pg := &g
g = 9
assert *pg == 9
*pg = 11
assert g == 11
