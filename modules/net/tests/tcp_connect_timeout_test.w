$import net

fn test_tcp_listener_local_addr() {
	listener := net.tcp_listen(net.addr_loopback(0), 4) or { panic('listen failed: ${err.msg()}') }
	defer {
		listener.close()
	}
	local :: listener.local_addr() or { panic('local_addr failed: ${err.msg()}') }
	assert local.ip == 0x7f00_0001
	assert local.port != 0
}

fn test_tcp_connect_timeout_connects() {
	listener := net.tcp_listen(net.addr_loopback(0), 4) or { panic('listen failed: ${err.msg()}') }
	defer {
		listener.close()
	}
	local :: listener.local_addr() or { panic('local_addr failed: ${err.msg()}') }
	client := net.tcp_connect_timeout(local, 2000) or { panic('connect failed: ${err.msg()}') }
	defer {
		client.close()
	}
	peer := net.Addr{}
	server := listener.accept(&peer) or { panic('accept failed: ${err.msg()}') }
	defer {
		server.close()
	}
	assert peer.ip == 0x7f00_0001
	assert client.write('ping'.bytes(), 4) or { 0 } == 4
}

fn test_tcp_connect_timeout_closed_port() {
	listener := net.tcp_listen(net.addr_loopback(0), 4) or { panic('listen failed: ${err.msg()}') }
	closed :: listener.local_addr() or { panic('local_addr failed: ${err.msg()}') }
	listener.close()
	net.tcp_connect_timeout(closed, 2000) or {
		assert err.msg().starts_with('net: connect()')
		assert err.code != 0
		return
	}
	panic('connecting to a closed port should error')
}

fn test_is_would_block() {
	assert !net.is_would_block(0)
}
