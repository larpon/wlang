$import net

fn test_poller_nonblocking_round_trip() {
	listener := net.tcp_listen(net.addr_loopback(0), 4) or { panic('listen failed: ${err.msg()}') }
	defer {
		listener.close()
	}
	local :: listener.local_addr() or { panic(err.msg()) }
	client := net.tcp_connect_start(local) or { panic('connect failed: ${err.msg()}') }
	defer {
		client.close()
	}
	poller := net.make_poller(4)
	defer {
		poller.free()
	}
	poller.add(listener.fd, net.c_pollin, u64(1))
	poller.add(client.fd, net.c_pollout, u64(2))
	accepted := false
	server := net.TcpSocket{}
	for _ in 0..50 {
		poller.wait(100) or { panic(err.msg()) }
		for i in 0..poller.len() {
			if poller.token(i) == u64(1) && poller.is_readable(i) && !accepted {
				peer := net.Addr{}
				server = listener.accept(&peer) or { panic(err.msg()) }
				accepted = true
			}
			if poller.token(i) == u64(2) && poller.is_writable(i) {
				client.finish_connect() or { panic(err.msg()) }
			}
		}
		if accepted && !client.is_connecting {
			break
		}
	}
	assert accepted
	assert !client.is_connecting
	defer {
		server.close()
	}
	net.set_nonblocking(server.fd) or { panic(err.msg()) }
	buf := []u8{len: 16}
	defer {
		buf.free()
	}
	result := net.IOResult.ok
	assert net.read_nonblocking(server.fd, &u8(buf.data), buf.len, &result) == 0
	assert result == .not_ready
	assert net.write_nonblocking(client.fd, &u8('ping'.str), 4, &result) == 4
	assert result == .ok
	got := 0
	for _ in 0..50 {
		got = net.read_nonblocking(server.fd, &u8(buf.data), buf.len, &result)
		if result != .not_ready {
			break
		}
		poller.clear()
		poller.add(server.fd, net.c_pollin, u64(3))
		poller.wait(100) or { panic(err.msg()) }
	}
	assert got == 4
	assert buf[0] == `p`
	net.close_write(client.fd)
	for _ in 0..50 {
		net.read_nonblocking(server.fd, &u8(buf.data), buf.len, &result)
		if result != .not_ready {
			break
		}
		poller.wait(20) or { panic(err.msg()) }
	}
	assert result == .eof
}

fn test_poller_remove_at() {
	poller := net.make_poller(4)
	poller.add(10, net.c_pollin, u64(1))
	poller.add(11, net.c_pollin, u64(2))
	poller.add(12, net.c_pollout, u64(3))
	poller.remove_at(0)
	assert poller.len() == 2
	assert poller.fd(0) == 12
	assert poller.token(0) == u64(3)
	assert poller.events(0) == net.c_pollout
	poller.free()
}
