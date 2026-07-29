// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A UDP echo example via loopback
$import net
$import mem

port :: u16(45580)

fn main() {
	al :: mem.default_allocator()

	// The server binds a known port, the client let the OS to pick one :)
	server := net.udp_bind(net.addr_loopback(port)) or {
		eprintln('cannot bind port ${port}: ${err.msg()}')
		return
	}
	client := net.udp_open() or {
		eprintln('cannot open a socket: ${err.msg()}')
		return
	}
	defer {
		client.close()
		server.close()
	}

	message :: 'socket_nostalgia'
	out := []u8{len: int(message.len)}
	for i := 0; i < int(message.len); i++ {
		out[i] = message.at(i)
	}
	client.send_to(out, out.len, net.addr_loopback(port)) or {
		eprintln('send failed: ${err.msg()}')
		return
	}

	// Both sockets are non-blocking, so we poll for data
	buf := []u8{len: 512}
	from := net.Addr{ip: 0, port: 0}
	got := 0
	for i := 0; i < 10000; i++ {
		got = server.recv_from(buf, &from) or {
			eprintln('recv failed: ${err.msg()}')
			return
		}
		if got > 0 {
			break
		}
	}
	if got == 0 {
		eprintln('no datagram arrived')
		return
	}

	where :: from.ip_str(al)
	println('server received ${got} bytes from ${where}')

	// Echo
	server.send_to(buf, got, from) or {
		eprintln('echo failed: ${err.msg()}')
		return
	}
	back := []u8{len: 512}
	echoed := 0
	for i := 0; i < 10000; i++ {
		echoed = client.recv_from(back, nil) or {
			eprintln('echo recv failed: ${err.msg()}')
			return
		}
		if echoed > 0 {
			break
		}
	}
	println('client got ${echoed} bytes back')
	assert echoed == int(message.len)
	for i := 0; i < echoed; i++ {
		assert back[i] == message.at(i)
	}
	println('ping-pong matched "${message}"')
}
