$import mem.leak
$import net

fn test_parse_endpoint_with_port_frees_its_parts() {
	la := leak.make_allocator()
	addr :: net.parse_endpoint('127.0.0.1:9001', u16(80), la.allocator()) or { panic('parse failed') }
	assert addr.port == u16(9001)
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_parse_endpoint_with_empty_port_frees_its_parts() {
	la := leak.make_allocator()
	addr :: net.parse_endpoint('127.0.0.1:', u16(80), la.allocator()) or { panic('parse failed') }
	assert addr.port == u16(80)
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_parse_endpoint_errors_free_its_parts() {
	la := leak.make_allocator()
	errors := 0
	_ := net.parse_endpoint('127.0.0.1:70000', u16(80), la.allocator()) or {
		errors++
		net.Addr{}
	}
	_ := net.parse_endpoint('bad host!:80', u16(80), la.allocator()) or {
		errors++
		net.Addr{}
	}
	assert errors == 2
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_parse_endpoint_resolve_error_frees_its_parts() {
	la := leak.make_allocator()
	errors := 0
	_ := net.parse_endpoint('nonexistent.invalid', u16(80), la.allocator()) or {
		errors++
		net.Addr{}
	}
	_ := net.parse_endpoint('nonexistent.invalid:80', u16(80), la.allocator()) or {
		errors++
		net.Addr{}
	}
	assert errors == 2
	assert la.ok(), la.summary(context.temp_allocator)
}
