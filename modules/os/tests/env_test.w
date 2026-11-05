$import os

fn test_env() {
	path :: os.getenv('PATH', context.@allocator) or { ''.clone(context.@allocator) }
	assert path.len > 0

	missing :: os.getenv('W_DEFINITELY_NOT_SET_XYZ_123', context.@allocator) or { 'fallback'.clone(context.@allocator) }
	assert missing == 'fallback'

	assert os.issetenv('PATH')
	assert !os.issetenv('W_DEFINITELY_NOT_SET_XYZ_123')

	os.setenv('W_ENV_TEST_VAR', 'hello', true)
	assert os.issetenv('W_ENV_TEST_VAR')
	v :: os.getenv('W_ENV_TEST_VAR', context.@allocator) or { 'missing'.clone(context.@allocator) }
	assert v == 'hello'

	os.unsetenv('W_ENV_TEST_VAR')
	assert !os.issetenv('W_ENV_TEST_VAR')
}
