$import './test_parallel' as test_parallel

fn main() {
  assert test_parallel.answer() == 42
  assert test_parallel.greeting() == 'hello'
  assert test_parallel.doubled(6) == 12
  assert test_parallel.abs_val(-5.0) == 5.0
}
