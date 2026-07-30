// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import sdl

// NOTE: This example may or may not open a window that is actually *visible*. On some versions of SDL3 and
// Linux / Wayland you may only see an entry in the window manager taskbar, that is expected behavior.

fn main() {
	sdl.init(sdl.init_video)
	win := sdl.create_window(c'Hello from W via SDL', 640, 480, 0)
	sdl.show_window(win)
	sdl.pump_events()
	sdl.delay(2000)
	sdl.destroy_window(win)
	sdl.quit()
}
