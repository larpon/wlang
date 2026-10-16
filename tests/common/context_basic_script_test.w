// Test basic context field read (default value)
assert context.user_index == 0

// Test context field write and read
context.user_index = 42
assert context.user_index == 42

// Test overwrite
context.user_index = 100
assert context.user_index == 100
