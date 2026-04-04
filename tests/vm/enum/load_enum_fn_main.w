$load './testloadenummod.w'

fn main() {
  n :: make_north()
  e :: make_east()
  assert !directions_equal(n, e)
  assert directions_equal(n, make_north())
  assert is_north(n)
  assert !is_north(e)
}
