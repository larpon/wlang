// Test calling a method on the implicit context in script mode

assert context.test_method() == 1
context.user_index = 42
assert context.test_method() == 43
