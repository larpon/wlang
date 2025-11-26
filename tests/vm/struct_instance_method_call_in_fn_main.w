struct Struct{
  f1 int
}

fn (s Struct) m1() int {
  return 42
}

fn main() {
  st :: Struct{}
  st.f1 = 1
  assert st.f1 == 1
  assert st.m1() == 42
}
