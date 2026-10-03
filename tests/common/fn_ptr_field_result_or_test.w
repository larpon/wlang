alias KeyResolver = fn (key string) !string

struct ResolverConfig {
	name     string
	resolver KeyResolver = nil
}

struct DirectResolver {
	resolver fn (key string) !string = nil
}

fn resolve_key(key string) !string {
	if key == 'bad' {
		return error('no ${key}')
	}
	return 'found ${key}'
}

fn via_alias(c &ResolverConfig, key string) !string {
	if c.resolver == nil {
		return error('no resolver')
	}
	found := c.resolver(key) or { return error('failed: ${err.msg()}') }
	return found
}

fn via_field(d &DirectResolver, key string) string {
	return d.resolver(key) or { err.msg() }
}

fn test_fn_ptr_field_result_or() {
	c := ResolverConfig{
		resolver: resolve_key
	}
	assert via_alias(&c, 'x') or { '' } == 'found x'
	assert via_alias(&c, 'bad') or { err.msg() } == 'failed: no bad'
	empty := ResolverConfig{}
	assert via_alias(&empty, 'x') or { err.msg() } == 'no resolver'
	d := DirectResolver{
		resolver: resolve_key
	}
	assert via_field(&d, 'y') == 'found y'
	assert via_field(&d, 'bad') == 'no bad'
}
