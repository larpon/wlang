fn main() {
  context.user_index = 7
  assert context.user_index == 7

  // TODO: will highly likely change:
  assert context.allocator.on_alloc == nil
  assert context.allocator.user_data == nil
}
