// Test push_context combined with function calls

fn read_context() int {
  return context.user_index
}

fn main() {
  context.user_index = 5
  push_context {
    context.user_index = 50
    assert read_context() == 50
  }
  assert read_context() == 5
}
