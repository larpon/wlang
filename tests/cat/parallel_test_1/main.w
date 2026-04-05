$import './test_parallel' as test_parallel

fn main() {
  assert test_parallel.answer() == 42
  assert test_parallel.greeting() == 'hello'
  assert test_parallel.doubled(6) == 12
  assert test_parallel.abs_val(-5.0) == 5.0
  assert test_parallel.is_green() == true
  assert test_parallel.point_sum(3, 4) == 7
  assert test_parallel.is_loaded_green() == true
  assert test_parallel.loaded_point_sum(3, 4) == 7
}
