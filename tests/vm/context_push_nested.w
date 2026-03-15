// Test nested push_context blocks

fn main() {
  context.user_index = 1
  push_context {
    context.user_index = 2
    assert context.user_index == 2
    push_context {
      context.user_index = 3
      assert context.user_index == 3
    }
    assert context.user_index == 2
  }
  assert context.user_index == 1
}
