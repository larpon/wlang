// Test push_context save/restore

fn main() {
  context.user_index = 10
  push_context {
    context.user_index = 20
    assert context.user_index == 20
  }
  assert context.user_index == 10
}
