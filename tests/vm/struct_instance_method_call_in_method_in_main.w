struct Struct{
  f1 int
}

fn (s Struct) m1() int {
  return 42
}

fn (s Struct) m2() int {
  return s.m1()
}

fn main() {
  st :: Struct{}
  st.f1 = 1
  assert st.f1 == 1
  assert st.m2() == 42
}
