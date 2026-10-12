struct Struct {
	f1 int = 1
}

s := Struct{}
println(s.f1)
assert s.f1 == 1
