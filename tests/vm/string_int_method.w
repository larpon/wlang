fn main() {
	assert '42'.int() == 42
	assert '-7'.int() == -7
	assert '+15'.int() == 15
	assert '0x1A'.int() == 26
	assert '0b101'.int() == 5
	assert '0o17'.int() == 15
	assert '1_000'.int() == 1000
	assert '10abc'.int() == 10
	assert ''.int() == 0
}
