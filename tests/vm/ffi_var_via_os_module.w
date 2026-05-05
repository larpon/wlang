$import os

fn main() {
  out := os.stdout()
  err := os.stderr()
  assert out != nil
  assert err != nil
  assert os.fflush(out) == 0
  assert os.fflush(err) == 0
}
