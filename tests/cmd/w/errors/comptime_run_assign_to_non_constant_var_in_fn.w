fn trigger_fn() bool {
  return true
}

fn bad_fn() {
  clicked := $run trigger_fn()
}

fn main() {
  bad_fn()
}
