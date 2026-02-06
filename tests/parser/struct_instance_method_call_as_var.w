struct Struct {
  f1 int
  f2 string
  f3 f64
}

fn (s Struct) add_to_f1(i int) {
  s.f1 += i
}

ins := Struct{}
// NOTE: the following construct will likely be *invalid* W.
// `ins` will become an implicit capture and require all kinds of tricks if not heap allocated etc.
// aka. complex nightmare stuff... we could consider, though, to let `add_to_f1_method` require to be called as:
// `add_to_f1_method(ins, x)` ...
add_to_f1_method := ins.add_to_f1
assert ins.f1 == 0
add_to_f1_method(1)
s := 5 // NOTE: tests that no redeclare is not happening with the `s` receiver in `add_to_f1` scope
assert ins.f1 == 1
f1 := ins.f1
add_to_f1_method(41)
assert ins.f1 == 42
add_to_f1_method_2 := ins.add_to_f1 // NOTE: this will likely be *invalid* W, see above
s = 6 // NOTE: tests that no redeclare is not happening with the `s` receiver in `add_to_f1` scope
add_to_f1_method_2(-2)
assert ins.f1 == 40
assert f1 == 1
add_to_f1_method_2(4)
assert ins.f1 == 44

assert f1 == 1

add_to_f1_method = add_to_f1_method_2 // NOTE: since the above assignment of method to var will likely be *invalid* W, this is also *invalid*
add_to_f1_method(1)
assert ins.f1 == 45

ins.f1 = -40
add_to_f1_method(82)
assert ins.f1 == 42

println(ins)
