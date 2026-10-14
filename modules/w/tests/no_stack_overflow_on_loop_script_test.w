n := 0
for i := 0; i < 10000; i++ {
	if i > 0 {
		n = n + 1
	}
}
assert n == 9999

m := 0
for i := 0; i < 100000; i++ {
	if i > 0 {
		m = m + 1
	}
}
assert m == 99999
