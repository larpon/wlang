$import mem

struct Event {
	kind  int
	count int
}

struct Reply {
	ok int
}

alias Handler = fn (e Event, user &void) Reply

struct Bus {
	on_event Handler
	user     &void
}

struct Unused {
	a int
	b int
}

struct UnusedReturn {
	c int
}

alias UnusedHandler = fn (u Unused, user &void) UnusedReturn

struct UnusedBus {
	on_thing UnusedHandler
}

fn count_events(e Event, user &void) Reply {
	n := &int(user)
	n[0] = n[0] + e.count
	return Reply{
		ok: e.kind
	}
}

fn make_bus(h Handler, user &void) Bus {
	return Bus{
		on_event: h
		user:     user
	}
}

fn call_or_zero(b Bus) int {
	if b.on_event == nil {
		return 0
	}
	r := b.on_event(Event{kind: 1, count: 1}, b.user)
	return r.ok
}

fn test_alias_fn_type_struct_param() {
	al := mem.default_allocator()
	total := &int(al.alloc(u64(8)))
	total[0] = 0

	b := make_bus(count_events, total)
	assert b.on_event != nil

	r1 := b.on_event(Event{kind: 3, count: 10}, b.user)
	assert r1.ok == 3
	assert total[0] == 10

	r2 := b.on_event(Event{kind: 4, count: 5}, b.user)
	assert r2.ok == 4
	assert total[0] == 15

	empty := Bus{}
	assert empty.on_event == nil
	assert call_or_zero(empty) == 0
	assert call_or_zero(b) == 1
	assert total[0] == 16

	al.free(total)
}
