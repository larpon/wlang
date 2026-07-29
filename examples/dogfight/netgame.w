// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import encoding.binary
$import mem
$import net

msg_hello :: 1
msg_welcome :: 2
msg_input :: 3
msg_snapshot :: 4
msg_options :: 5
msg_bye :: 6

snap_max_bullets :: 48
snap_max_flak :: 24
snap_max_expl :: 12

packet_max :: 1200

snap_every :: 2

link_timeout :: f32(6.0)

reconcile_snap :: f32(14.0)
reconcile_ease :: f32(0.30)

struct Buf {
	data []u8
	pos  int
	bad  bool
}

fn (b &Buf) write_u8(v int) {
	if b.pos >= b.data.len {
		b.bad = true
		return
	}
	b.data[b.pos] = u8(v & 0xff)
	b.pos = b.pos + 1
}

fn (b &Buf) write_u16(v int) {
	if b.pos + 2 > b.data.len {
		b.bad = true
		return
	}
	binary.write_le_u16(b.data, b.pos, u16(v & 0xffff))
	b.pos = b.pos + 2
}

fn (b &Buf) write_i16(v int) {
	x := v
	if x < -32768 {
		x = -32768
	}
	if x > 32767 {
		x = 32767
	}
	if x < 0 {
		x = x + 65536
	}
	b.write_u16(x)
}

fn (b &Buf) write_u32(v u32) {
	if b.pos + 4 > b.data.len {
		b.bad = true
		return
	}
	binary.write_le_u32(b.data, b.pos, v)
	b.pos = b.pos + 4
}

fn (b &Buf) read_u8() int {
	if b.pos >= b.data.len {
		b.bad = true
		return 0
	}
	v :: int(b.data[b.pos])
	b.pos = b.pos + 1
	return v
}

fn (b &Buf) read_u16() int {
	if b.pos + 2 > b.data.len {
		b.bad = true
		return 0
	}
	v :: int(binary.read_le_u16(b.data, b.pos))
	b.pos = b.pos + 2
	return v
}

// read_i16 reads a signed 16 bit value.
fn (b &Buf) read_i16() int {
	v :: b.read_u16()
	if v >= 32768 {
		return v - 65536
	}
	return v
}

fn (b &Buf) read_u32() u32 {
	if b.pos + 4 > b.data.len {
		b.bad = true
		return u32(0)
	}
	v :: binary.read_le_u32(b.data, b.pos)
	b.pos = b.pos + 4
	return v
}

// qp packs a position
fn qp(v f32) int {
	return int(v * 8.0)
}

// up_ unpacks a position
fn up_(v int) f32 {
	return f32(v) / 8.0
}

// qa packs an angle
fn qa(v f32) int {
	return int(v * 5000.0)
}

// ua unpacks an angle
fn ua(v int) f32 {
	return f32(v) / 5000.0
}

// qs packs airspeed
fn qs(v f32) int {
	return int(v * 100.0)
}

// us unpacks airspeed
fn us(v int) f32 {
	return f32(v) / 100.0
}

// pack returns a player control as 1 byte
fn (i &Input) pack() int {
	v := 0
	if i.rot_ccw {
		v = v | 1
	}
	if i.rot_cw {
		v = v | 2
	}
	if i.throttle {
		v = v | 4
	}
	if i.bomb {
		v = v | 8
	}
	if i.fire {
		v = v | 16
	}
	return v
}

// unpack_input returns a player control from byte `v`
fn unpack_input(v int) Input {
	return Input{
		rot_ccw:  (v & 1) != 0
		rot_cw:   (v & 2) != 0
		throttle: (v & 4) != 0
		bomb:     (v & 8) != 0
		fire:     (v & 16) != 0
	}
}

// pack returns game options as 1 byte
fn (o &Options) pack() int {
	v := 0
	if o.auto_throttle {
		v = v | 1
	}
	if o.air_collisions {
		v = v | 2
	}
	if o.two_bombs {
		v = v | 4
	}
	if o.max_altitude {
		v = v | 8
	}
	return v
}

// unpack_options returns game options from byte `v`
fn unpack_options(v int) Options {
	return Options{
		auto_throttle:  (v & 1) != 0
		air_collisions: (v & 2) != 0
		two_bombs:      (v & 4) != 0
		max_altitude:   (v & 8) != 0
	}
}

struct Net {
	mode      int
	side      Side
	is_server bool
	enabled   bool
	sock      net.UdpSocket

	opts      Options // joining play with these options

	// Host tracking of clients
	addr_gb   net.Addr
	addr_de   net.Addr
	have_gb   bool
	have_de   bool
	silent_gb f32
	silent_de f32

	// Client tracking of host
	server    net.Addr
	joined    bool
	silent    f32
	hello_in  f32

	// Inputs
	remote_gb Input
	remote_de Input
	tx        []u8 // outgoing (transfer) help buffer
	rx        []u8 // incoming (receive) help buffer
	ticks     u32
	status    string
}

fn make_net(cfg Config) Net {
	return Net{
		mode:      cfg.mode
		side:      .gb
		is_server: false
		enabled:   false
		sock:      net.UdpSocket{fd: -1}
		opts:      Options{
			auto_throttle:  true
			air_collisions: false
			two_bombs:      false
			max_altitude:   true
		}
		addr_gb:   net.Addr{ip: 0, port: 0}
		addr_de:   net.Addr{ip: 0, port: 0}
		server:    net.Addr{ip: 0, port: 0}
		remote_gb: Input{}
		remote_de: Input{}
		tx:        []u8{len: packet_max}
		rx:        []u8{len: packet_max}
		status:    ''
	}
}

fn (n &Net) start(cfg Config) bool {
	// Local / solo need no net / sockets
	if cfg.mode == mode_local || cfg.mode == mode_solo {
		n.status = ''
		return true
	}
	if cfg.mode == mode_host || cfg.mode == mode_server {
		n.is_server = true
		n.side = .gb
		listen_sock := net.udp_bind(net.addr_any(cfg.port)) or {
			eprintln('dogfight: failed listening on port ${cfg.port}: ${err.msg()}')
			return false
		}
		n.sock = listen_sock
		n.enabled = true
		if cfg.mode == mode_host {
			n.have_gb = true
			n.status = 'WAITING FOR PLAYER 2'
		} else {
			n.status = 'WAITING FOR BOTH PLAYERS'
		}
		println('dogfight: listening on UDP port ${cfg.port}')
		return true
	}

	// Join...
	n.side = .de
	target := net.parse_endpoint(cfg.peer, default_port, mem.default_allocator()) or {
		eprintln('dogfight: can not use "${cfg.peer}": ${err.msg()}')
		return false
	}
	client_sock := net.udp_open() or {
		eprintln('dogfight: can not open a socket: ${err.msg()}')
		return false
	}
	n.sock = client_sock
	n.server = target
	n.enabled = true
	n.status = 'CONNECTING'
	target_port :: target.port
	println('dogfight: joining ${cfg.peer} on UDP port ${target_port}')
	return true
}

fn (n &Net) send(len int, to net.Addr) {
	if len <= 0 {
		return
	}
	net.udp_send_to(&n.sock, n.tx, len, to) or { 0 }
}

fn (n &Net) poll(from &net.Addr) int {
	got := net.udp_recv_from(&n.sock, n.rx, from) or { 0 }
	return got
}

fn (n &Net) close() {
	net.udp_close(&n.sock)
}

// stop sends a "goodbye" and close the socket.
fn (n &Net) stop() {
	if !n.enabled {
		return
	}
	b := Buf{data: n.tx, pos: 0}
	b.write_u8(msg_bye)
	if n.is_server {
		if n.have_de {
			n.send(b.pos, n.addr_de)
		}
		if n.have_gb && n.mode == mode_server {
			n.send(b.pos, n.addr_gb)
		}
	} else {
		n.send(b.pos, n.server)
	}
	n.close()
	n.enabled = false
}

// free releases resources used by `n`.
fn (n &Net) free() {
	n.tx.free()
	n.rx.free()
}

// count_active returns a count of items active in `list` are in play, limited to `max`.
fn count_active(list []$T, max int) int {
	n := 0
	for i := 0; i < list.len && n < max; i++ {
		if list[i].active {
			n = n + 1
		}
	}
	return n
}

fn (n &Net) write_snapshot(w &World) int {
	b := Buf{data: n.tx, pos: 0}
	b.write_u8(msg_snapshot)
	b.write_u32(w.tick)
	flags := 0
	if w.paused {
		flags = flags | 1
	}
	b.write_u8(flags)
	b.write_u8(n.remote_gb.pack())
	b.write_u8(n.remote_de.pack())
	b.write_u16(w.scores[side_gb])
	b.write_u16(w.scores[side_de])

	for s := 0; s < 2; s++ {
		p :: w.planes[s]
		b.write_i16(qp(p.x))
		b.write_i16(qp(p.y))
		b.write_i16(qa(p.angle))
		b.write_i16(qs(p.speed))
		pf := 0
		if p.alive {
			pf = pf | 1
		}
		if p.on_ground {
			pf = pf | 2
		}
		if p.stalled {
			pf = pf | 4
		}
		if p.throttle {
			pf = pf | 8
		}
		if p.dying > 0.0 {
			pf = pf | 16
		}
		b.write_u8(pf)
		b.write_u8(p.bombs)
		b.write_u8(int(p.prop * 40.0) & 0xff)
	}

	// Bullets
	count := count_active(w.bullets, snap_max_bullets)
	b.write_u8(count)
	written := 0
	for i := 0; i < w.bullets.len && written < count; i++ {
		bl :: w.bullets[i]
		if !bl.active {
			continue
		}
		b.write_i16(qp(bl.x))
		b.write_i16(qp(bl.y))
		bf := u8(bl.owner) & 1
		if bl.from_plane {
			bf = bf | 2
		}
		b.write_u8(bf)
		written = written + 1
	}

	// Bombs
	count = count_active(w.bombs, w.bombs.len)
	b.write_u8(count)
	written = 0
	for i := 0; i < w.bombs.len && written < count; i++ {
		bm :: w.bombs[i]
		if !bm.active {
			continue
		}
		b.write_i16(qp(bm.x))
		b.write_i16(qp(bm.y))
		written = written + 1
	}

	// Misc. (flak, shells, bursts...)
	count = count_active(w.flak, snap_max_flak)
	b.write_u8(count)
	written = 0
	for i := 0; i < w.flak.len && written < count; i++ {
		fk :: w.flak[i]
		if !fk.active {
			continue
		}
		b.write_i16(qp(fk.x))
		b.write_i16(qp(fk.y))
		b.write_u8(int(fk.burst * 200.0) & 0xff)
		written = written + 1
	}

	// Zeppelins
	count = count_active(w.zeppelins, w.zeppelins.len)
	b.write_u8(count)
	written = 0
	for i := 0; i < w.zeppelins.len && written < count; i++ {
		z :: w.zeppelins[i]
		if !z.active {
			continue
		}
		b.write_i16(qp(z.x))
		b.write_i16(qp(z.y))
		zf := u8(z.side) & 1
		if z.vx > 0.0 {
			zf = zf | 2
		}
		b.write_u8(zf)
		written = written + 1
	}

	// Subs
	count = count_active(w.subs, w.subs.len)
	b.write_u8(count)
	written = 0
	for i := 0; i < w.subs.len && written < count; i++ {
		sb :: w.subs[i]
		if !sb.active {
			continue
		}
		b.write_i16(qp(sb.x))
		b.write_i16(qp(sb.y))
		sf := u8(sb.side) & 1
		if sb.vx > 0.0 {
			sf = sf | 2
		}
		b.write_u8(sf)
		written = written + 1
	}

	// Bases
	ef := 0
	if w.hangars[side_gb].alive {
		ef = ef | 1
	}
	if w.hangars[side_de].alive {
		ef = ef | 2
	}
	if w.guns[side_gb].alive {
		ef = ef | 4
	}
	if w.guns[side_de].alive {
		ef = ef | 8
	}
	if w.guns[side_gb].flak {
		ef = ef | 16
	}
	if w.guns[side_de].flak {
		ef = ef | 32
	}
	b.write_u8(ef)

	// Explosions (only for show, but should look the same?)
	// TODO: could maybe be done with client timers? They should be deterministic.. right?
	count = count_active(w.explosions, snap_max_expl)
	b.write_u8(count)
	written = 0
	for i := 0; i < w.explosions.len && written < count; i++ {
		e :: w.explosions[i]
		if !e.active {
			continue
		}
		b.write_i16(qp(e.x))
		b.write_i16(qp(e.y))
		b.write_u8(int(e.t * 200.0) & 0xff)
		b.write_u8(int(e.size) & 0xff)
		b.write_u8(e.bob & 0xff)
		written = written + 1
	}

	if b.bad {
		return 0
	}
	return b.pos
}

fn (n &Net) read_snapshot(w &World, data []u8, len int, own_side Side) {
	b := Buf{data: data, pos: 1}
	tick :: b.read_u32()
	flags :: b.read_u8()
	w.paused = (flags & 1) != 0
	n.remote_gb = unpack_input(b.read_u8())
	n.remote_de = unpack_input(b.read_u8())
	w.scores[side_gb] = b.read_u16()
	w.scores[side_de] = b.read_u16()
	w.tick = tick

	for s := 0; s < 2; s++ {
		px :: up_(b.read_i16())
		py :: up_(b.read_i16())
		pa :: ua(b.read_i16())
		ps :: us(b.read_i16())
		pf :: b.read_u8()
		pb :: b.read_u8()
		pr :: b.read_u8()
		p := w.planes[s]
		alive :: (pf & 1) != 0
		grounded :: (pf & 2) != 0

		hard :: p.alive != alive || p.on_ground != grounded || Side(s) != own_side
		p.alive = alive
		p.on_ground = grounded
		p.stalled = (pf & 4) != 0
		p.throttle = (pf & 8) != 0

		p.dying = if (pf & 16) != 0 { w.tune.twirl_life } else { f32(0.0) }
		p.bombs = pb
		p.side = Side(s)
		if hard {
			p.x = px
			p.y = py
			p.angle = pa
			p.speed = ps
			p.prop = f32(pr) / 40.0
		} else {
			// own plane interpolate toward the host state (unless gap is too large)
			dx :: shortest_dx(p.x, px)
			dy :: py - p.y
			if fabs(dx) > reconcile_snap || fabs(dy) > reconcile_snap {
				p.x = px
				p.y = py
				p.angle = pa
				p.speed = ps
			} else {
				p.x = wrap_x(p.x + dx * reconcile_ease)
				p.y = p.y + dy * reconcile_ease
				p.speed = p.speed + (ps - p.speed) * reconcile_ease
				p.angle = wrap_angle(p.angle + shortest_angle(p.angle, pa) * reconcile_ease)
			}
		}
		w.planes[s] = p
	}

	// Bullets
	nb :: b.read_u8()
	for i := 0; i < w.bullets.len; i++ {
		w.bullets[i].active = false
	}
	for i := 0; i < nb; i++ {
		bx :: up_(b.read_i16())
		by :: up_(b.read_i16())
		bf :: b.read_u8()
		if i < w.bullets.len {
			w.bullets[i] = Bullet{
				active:     true
				x:          bx
				y:          by
				life:       w.tune.bullet_life
				owner:      Side(bf & 1)
				from_plane: (bf & 2) != 0
			}
		}
	}

	// Bombs
	nbo :: b.read_u8()
	for i := 0; i < w.bombs.len; i++ {
		w.bombs[i].active = false
	}
	for i := 0; i < nbo; i++ {
		bx :: up_(b.read_i16())
		by :: up_(b.read_i16())
		if i < w.bombs.len {
			w.bombs[i] = Bomb{
				active: true
				x:      bx
				y:      by
			}
		}
	}

	// Misc.
	nf :: b.read_u8()
	for i := 0; i < w.flak.len; i++ {
		w.flak[i].active = false
	}
	for i := 0; i < nf; i++ {
		fx :: up_(b.read_i16())
		fy :: up_(b.read_i16())
		fb :: b.read_u8()
		if i < w.flak.len {
			w.flak[i] = Flak{
				active:   true
				x:        fx
				y:        fy
				burst:    f32(fb) / 200.0
				airburst: fb > 0
			}
		}
	}

	// Zeppelins
	nz :: b.read_u8()
	for i := 0; i < w.zeppelins.len; i++ {
		w.zeppelins[i].active = false
	}
	for i := 0; i < nz; i++ {
		zx :: up_(b.read_i16())
		zy :: up_(b.read_i16())
		zf :: b.read_u8()
		if i < w.zeppelins.len {
			vx := -w.tune.zep_speed
			if (zf & 2) != 0 {
				vx = w.tune.zep_speed
			}
			w.zeppelins[i] = Zeppelin{
				active: true
				side:   Side(zf & 1)
				x:      zx
				y:      zy
				vx:     vx
			}
		}
	}

	// Subs
	ns :: b.read_u8()
	for i := 0; i < w.subs.len; i++ {
		w.subs[i].active = false
	}
	for i := 0; i < ns; i++ {
		sx :: up_(b.read_i16())
		sy :: up_(b.read_i16())
		sf :: b.read_u8()
		if i < w.subs.len {
			vx := -w.tune.sub_speed
			if (sf & 2) != 0 {
				vx = w.tune.sub_speed
			}
			w.subs[i] = Sub{
				active: true
				side:   Side(sf & 1)
				x:      sx
				y:      sy
				vx:     vx
			}
		}
	}

	// Bases
	ef :: b.read_u8()
	w.hangars[side_gb].alive = (ef & 1) != 0
	w.hangars[side_de].alive = (ef & 2) != 0
	w.guns[side_gb].alive = (ef & 4) != 0
	w.guns[side_de].alive = (ef & 8) != 0
	w.guns[side_gb].flak = (ef & 16) != 0
	w.guns[side_de].flak = (ef & 32) != 0

	// Explosions
	ne :: b.read_u8()
	for i := 0; i < w.explosions.len; i++ {
		w.explosions[i].active = false
	}
	for i := 0; i < ne; i++ {
		ex :: up_(b.read_i16())
		ey :: up_(b.read_i16())
		et :: b.read_u8()
		es :: b.read_u8()
		eb :: b.read_u8()
		if i < w.explosions.len {
			w.explosions[i] = Explosion{
				active: true
				x:      ex
				y:      ey
				t:      f32(et) / 200.0
				size:   f32(es)
				bob:    eb
			}
		}
	}
}

fn is_same_addr(a net.Addr, b net.Addr) bool {
	return a.ip == b.ip && a.port == b.port
}

fn (n &Net) receive(w &World) {
	if !n.enabled {
		return
	}
	for {
		from := net.Addr{}
		got := n.poll(&from)
		if got <= 0 {
			break
		}
		kind :: int(n.rx[0])

		if n.is_server {
			if kind == msg_hello {
				n.accept(from)
			} else if kind == msg_input {
				b := Buf{data: n.rx, pos: 1}
				b.read_u32()
				bits :: b.read_u8()
				if n.have_de && is_same_addr(from, n.addr_de) {
					n.remote_de = unpack_input(bits)
					n.silent_de = 0.0
				} else if n.have_gb && is_same_addr(from, n.addr_gb) && n.mode == mode_server {
					n.remote_gb = unpack_input(bits)
					n.silent_gb = 0.0
				}
			} else if kind == msg_bye {
				if n.have_de && is_same_addr(from, n.addr_de) {
					n.have_de = false
					n.status = 'PLAYER 2 LEFT'
				}
			}
			continue
		}

		// Client
		if kind == msg_welcome {
			b := Buf{data: n.rx, pos: 1}
			n.side = Side(b.read_u8() & 1)
			w.opts = unpack_options(b.read_u8())
			n.joined = true
			n.silent = 0.0
			n.status = ''
		} else if kind == msg_options {
			b := Buf{data: n.rx, pos: 1}
			rules :: unpack_options(b.read_u8())
			seed :: b.read_u32()
			w.reset(rules, seed)
			n.silent = 0.0
		} else if kind == msg_snapshot {
			n.read_snapshot(w, n.rx, got, n.side)
			n.joined = true
			n.silent = 0.0
			n.status = ''
		} else if kind == msg_bye {
			n.status = 'HOST CLOSED THE GAME'
			n.joined = false
		}
	}
}

fn (n &Net) accept(from net.Addr) {
	if n.have_de && is_same_addr(from, n.addr_de) {
		n.send_welcome(from, .de)
		return
	}
	if n.have_gb && is_same_addr(from, n.addr_gb) {
		n.send_welcome(from, .gb)
		return
	}
	if !n.have_gb {
		n.addr_gb = from
		n.have_gb = true
		n.silent_gb = 0.0
		n.send_welcome(from, .gb)
	} else if !n.have_de {
		n.addr_de = from
		n.have_de = true
		n.silent_de = 0.0
		n.send_welcome(from, .de)
	} else {
		return
	}
	if n.have_gb && n.have_de {
		n.status = ''
	} else if n.mode == mode_server {
		n.status = 'WAITING FOR ONE MORE PLAYER'
	}
}

fn (n &Net) send_welcome(to net.Addr, side Side) {
	b := Buf{data: n.tx, pos: 0}
	b.write_u8(msg_welcome)
	b.write_u8(u8(side))
	b.write_u8(n.opts.pack())
	n.send(b.pos, to)
	println('dogfight: player joined as ${side.name()}')
}

fn (n &Net) send_options(o Options) {
	n.opts = o
	if !n.enabled || !n.is_server {
		return
	}
	b := Buf{data: n.tx, pos: 0}
	b.write_u8(msg_options)
	b.write_u8(o.pack())
	b.write_u32(default_seed)
	if n.have_de {
		n.send(b.pos, n.addr_de)
	}
	if n.have_gb && n.mode == mode_server {
		n.send(b.pos, n.addr_gb)
	}
}

fn (n &Net) before_step(w &World, in_gb &Input, in_de &Input) {
	if n.mode == mode_local || n.mode == mode_solo || !n.enabled {
		return
	}
	n.receive(w)

	if n.is_server {
		if n.mode == mode_host {
			n.remote_gb = *in_gb
			*in_de = n.remote_de
		} else {
			*in_gb = n.remote_gb
			*in_de = n.remote_de
		}
		return
	}

	if n.side == .de {
		n.remote_de = *in_de
		*in_gb = n.remote_gb
	} else {
		n.remote_gb = *in_gb
		*in_de = n.remote_de
	}
}

fn (n &Net) after_step(w &World) {
	if n.mode == mode_local || n.mode == mode_solo || !n.enabled {
		return
	}
	n.ticks = n.ticks + 1

	if n.is_server {
		n.silent_de = n.silent_de + tick_dt
		if n.mode == mode_server {
			n.silent_gb = n.silent_gb + tick_dt
		}
		if n.have_de && n.silent_de > link_timeout {
			n.have_de = false
			n.status = 'PLAYER 2 TIMED OUT'
		}
		if n.mode == mode_server && n.have_gb && n.silent_gb > link_timeout {
			n.have_gb = false
			n.status = 'PLAYER 1 TIMED OUT'
		}
		if n.ticks % snap_every != 0 {
			return
		}
		len :: n.write_snapshot(w)
		if len <= 0 {
			return
		}
		if n.have_de {
			n.send(len, n.addr_de)
		}
		if n.have_gb && n.mode == mode_server {
			n.send(len, n.addr_gb)
		}
		return
	}

	n.silent = n.silent + tick_dt
	if !n.joined {
		n.hello_in = n.hello_in - tick_dt
		if n.hello_in <= 0.0 {
			n.hello_in = 0.5
			hello := Buf{data: n.tx, pos: 0}
			hello.write_u8(msg_hello)
			n.send(hello.pos, n.server)
		}
		return
	}
	if n.silent > link_timeout {
		n.status = 'CONNECTION LOST'
		n.joined = false
		return
	}
	own := n.remote_de
	if n.side == .gb {
		own = n.remote_gb
	}
	packet := Buf{data: n.tx, pos: 0}
	packet.write_u8(msg_input)
	packet.write_u32(n.ticks)
	packet.write_u8(own.pack())
	n.send(packet.pos, n.server)
}

fn (n &Net) ready() bool {
	if n.mode == mode_local || n.mode == mode_solo {
		return true
	}
	if !n.enabled {
		return false
	}
	if n.is_server {
		return n.have_gb && n.have_de
	}
	return n.joined
}
