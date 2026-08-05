// w:fmt off
struct Cfg {
	peer      string
	scale     int
	dump_tune bool

	classic   bool = true
}

struct Tune {
	// flight
	rot_rate     f32 = 2.9
	thrust_accel f32 = 29.0

	// stall
	stall_speed  f32 = 20.0
}
