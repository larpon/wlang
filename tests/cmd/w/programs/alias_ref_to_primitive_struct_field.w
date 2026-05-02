alias RefInt = &int

struct Holder {
  p RefInt
}

fn main() {
  h := Holder{p: nil}
  assert h.p == nil
  if h.p == nil {
    println("nil holder")
  }
  x := 7
  h2 := Holder{p: &x}
  assert h2.p != nil
  if h2.p != nil {
    println("non-nil holder")
  }
}
