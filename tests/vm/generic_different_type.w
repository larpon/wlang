struct DBFoo {}

struct DBFoo2 {}

struct ConnectionPoolGeneric.<$T> {
	connections chan $T
}

fn (f &DBFoo) close() {}

fn (f &DBFoo2) close() {}

pub fn new_conn_pool(size int) !&ConnectionPoolGeneric.<$T> {
	$if $typeof(T).name == 'DBFoo2' {
		pool := &ConnectionPoolGeneric.<DBFoo2>{
			connections: chan DBFoo2{cap: size}
		}
		return pool
	} $else {
		return error('')
	}
}

pub fn (pool &ConnectionPoolGeneric.<$T>) acquire() !$T {
	conn := <-pool.connections or { return error('Failed mysql') }
	return conn
}

pub fn (pool &ConnectionPoolGeneric.<$T>) release(conn $T) {
	pool.connections <- conn
}

pub fn (pool &ConnectionPoolGeneric.<$T>) close() {
	for _ in 0..pool.connections.len {
		conn := <-pool.connections or { break }
		conn.close()
	}
}

fn test_main() {
	pool := new_conn_pool.<DBFoo>(5) or {
		assert true
		return
	}
	pool.close()
}

fn main() {
	test_main()
}
