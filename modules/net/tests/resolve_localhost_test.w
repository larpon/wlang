$import net

fn test_resolve_localhost() {
	direct :: net.resolve('127.0.0.1', 80) or { panic('resolve failed: ${err.msg()}') }
	assert direct.ip == 0x7f00_0001
	assert direct.port == 80

	local :: net.resolve('localhost', 8080) or { panic('localhost did not resolve: ${err.msg()}') }
	// Any loopback address is accepted, `localhost` is not necessarily required to be 127.0.0.1...
	assert (local.ip >> 24) & 0xff == 127
	assert local.port == 8080

	net.resolve('no.such.host.invalid', 1) or {
		println('unresolvable host reported')
		return
	}
	panic('an unresolvable host should error')
}
