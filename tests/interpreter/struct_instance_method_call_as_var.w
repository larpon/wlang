struct Struct {
  f1 int
  f2 string
  f3 f64
}

fn (s Struct) add_to_f1(i int) {
  s.f1 += i
}

ins := Struct{}
f1_m := ins.add_to_f1
assert ins.f1 == 0
f1_m(1)
s := 5 // NOTE: tests that no redeclare is not happening with the `s` receiver in `add_to_f1` scope
assert ins.f1 == 1
f1 := ins.f1
f1_m(41)
assert ins.f1 == 42
f1_2_m := ins.add_to_f1
s = 6 // NOTE: tests that no redeclare is not happening with the `s` receiver in `add_to_f1` scope
f1_2_m(-2)
assert ins.f1 == 40
assert f1 == 1
f1_2_m(4)
assert ins.f1 == 44
assert f1 == 1
println(ins)
