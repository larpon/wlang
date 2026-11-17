// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

// `NtSuspendProcess` and `NtResumeProcess` are not declared in any Windows header
ntdll :: $system_library 'ntdll'
$c ntdll {
	$flag .ld -lntdll
}

fn GenerateConsoleCtrlEvent(event u32, pgid u32) int $foreign kernel32

fn TerminateProcess(process &void, exit_code u32) int $foreign kernel32

fn PeekNamedPipe(h_named_pipe &void, lp_buffer &void, n_buffer_size u32, lp_bytes_read &void, lp_total_bytes_avail &void, lp_bytes_left_this_message &void) int $foreign kernel32

fn CreatePipe(h_read_pipe &void, h_write_pipe &void, lp_pipe_attributes &void, n_size u32) int $foreign kernel32

fn SetHandleInformation(h_object &void, dw_mask u32, dw_flags u32) int $foreign kernel32

fn CreateProcessW(lp_application_name &u16, lp_command_line &u16, lp_process_attributes &void, lp_thread_attributes &void, b_inherit_handles int, dw_creation_flags u32, lp_environment &void, lp_current_directory &u16, lp_startup_info &void, lp_process_information &void) int $foreign kernel32

fn ExpandEnvironmentStringsW(lp_src &u16, lp_dst &u16, n_size u32) u32 $foreign kernel32

fn WaitForSingleObject(h_handle &void, dw_milliseconds u32) u32 $foreign kernel32

fn GetExitCodeProcess(h_process &void, lp_exit_code &u32) int $foreign kernel32

fn ReadFile(h_file &void, lp_buffer &void, n_number_of_bytes_to_read u32, lp_number_of_bytes_read &u32, lp_overlapped &void) int $foreign kernel32

fn WriteFile(h_file &void, lp_buffer &void, n_number_of_bytes_to_write u32, lp_number_of_bytes_written &u32, lp_overlapped &void) int $foreign kernel32

fn GetLastError() u32 $foreign kernel32

fn Sleep(dw_milliseconds u32) $foreign kernel32

fn NtSuspendProcess(process &void) u32 $foreign ntdll

fn NtResumeProcess(process &void) u32 $foreign ntdll

// TODO: needs a C header parser:
// C `<windows.h>` constants
c_handle_flag_inherit :: 0x00000001
c_startf_usestdhandles :: 0x00000100
c_create_no_window :: 0x08000000
c_normal_priority_class :: 0x00000020
c_create_new_process_group :: 0x00000200
c_create_unicode_environment :: 0x00000400
c_ctrl_break_event :: 1
c_infinite :: u32(0xFFFFFFFF)
c_wait_object_0 :: u32(0)
c_still_active :: 259
c_command_line_max :: 32768 // UTF-16 units of a command line including NUL

pub struct ProcessInformation {
	h_process     &void
	h_thread      &void
	dw_process_id u32
	dw_thread_id  u32
}

struct StartupInfo {
	cb                 u32
	lp_reserved        &u16
	lp_desktop         &u16
	lp_title           &u16
	dw_x               u32
	dw_y               u32
	dw_x_size          u32
	dw_y_size          u32
	dw_x_count_chars   u32
	dw_y_count_chars   u32
	dw_fill_attributes u32
	dw_flags           u32
	w_show_window      u16
	cb_reserved2       u16
	lp_reserved2       &u8
	h_std_input        &void
	h_std_output       &void
	h_std_error        &void
}

struct SecurityAttributes {
	n_length               u32
	lp_security_descriptor &void
	b_inherit_handle       bool
}

fn failed_cfn_report_error(ok bool, label string) {
	if ok {
		return
	}
	error_num := int(GetLastError())
	error_msg :: get_error_msg(error_num, context.temp_allocator)
	eprintln('failed ${label}: ${error_msg}'@temp)
	exit(1)
}

fn close_valid_handle(p &void) {
	h := &&u32(p)
	if *h != &u32(nil) {
		CloseHandle(*h)
		*h = &u32(nil)
	}
}

pub struct WProcess {
	proc_info          ProcessInformation
	command_line       [65536]u8
	child_stdin_read   &u32
	child_stdin_write  &u32

	child_stdout_read  &u32
	child_stdout_write &u32

	child_stderr_read  &u32
	child_stderr_write &u32
}

fn (p &Process) win_spawn_process() int {
	to_be_freed := []&void{cap: 5}
	defer {
		for idx := to_be_freed.len - 1; idx >= 0; idx-- {
			context.@allocator.free(to_be_freed[idx])
		}
		to_be_freed.free()
	}
	t := p.arena.allocator()
	p.filename = abs_path(p.filename, t) // expand the path to an absolute one, in case we later change the working folder
	wdata := &WProcess{
		child_stdin_read:   nil
		child_stdin_write:  nil
		child_stdout_read:  nil
		child_stdout_write: nil
		child_stderr_read:  nil
		child_stderr_write: nil
		@allocator:         t
	}
	p.wdata = &void(wdata)
	start_info := StartupInfo{
		lp_reserved2: nil
		lp_reserved:  nil
		lp_desktop:   nil
		lp_title:     nil
		cb:           u32($sizeof(StartupInfo))
	}
	if p.use_stdio_ctl {
		sa := SecurityAttributes{}
		sa.n_length = u32($sizeof(SecurityAttributes)) // C's `sizeof(SECURITY_ATTRIBUTES)`
		sa.b_inherit_handle = true

		create_pipe_ok0 := CreatePipe(&wdata.child_stdin_read, &wdata.child_stdin_write, &sa, 65536) != 0
		failed_cfn_report_error(create_pipe_ok0, 'CreatePipe stdin')
		set_handle_info_ok0 := SetHandleInformation(wdata.child_stdin_write, u32(c_handle_flag_inherit), 0) != 0
		failed_cfn_report_error(set_handle_info_ok0, 'SetHandleInformation')
		create_pipe_ok1 := CreatePipe(&wdata.child_stdout_read, &wdata.child_stdout_write, &sa, 65536) != 0
		failed_cfn_report_error(create_pipe_ok1, 'CreatePipe stdout')
		set_handle_info_ok1 := SetHandleInformation(wdata.child_stdout_read, u32(c_handle_flag_inherit), 0) != 0
		failed_cfn_report_error(set_handle_info_ok1, 'SetHandleInformation')
		create_pipe_ok2 := CreatePipe(&wdata.child_stderr_read, &wdata.child_stderr_write, &sa, 65536) != 0
		failed_cfn_report_error(create_pipe_ok2, 'CreatePipe stderr')
		set_handle_info_ok2 := SetHandleInformation(wdata.child_stderr_read, u32(c_handle_flag_inherit), 0) != 0
		failed_cfn_report_error(set_handle_info_ok2, 'SetHandleInformation stderr')
		start_info.h_std_input = wdata.child_stdin_read
		start_info.h_std_output = wdata.child_stdout_write
		start_info.h_std_error = wdata.child_stderr_write
		start_info.dw_flags = u32(c_startf_usestdhandles)
	}
	cmd := windows_command_line(p.filename, p.args, t) or {
		p.err = err.msg().clone(t)
		p.status = .exited
		p.code = -1
		return -1
	}
	cmd_wide_ptr := cmd.to_wide()
	to_be_freed << &void(cmd_wide_ptr)
	cmd_wide_len := 0
	for cmd_wide_ptr[cmd_wide_len] != 0 {
		cmd_wide_len++
	}
	if cmd_wide_len >= c_command_line_max {
		p.err = 'the command line is ${cmd_wide_len} characters, Windows allows ${c_command_line_max - 1}'.clone(t)
		p.status = .exited
		p.code = -1
		return -1
	}
	// CreateProcessW can change the command line so we use a copy
	mem.memcpy(&wdata.command_line[0], cmd_wide_ptr, isize((cmd_wide_len + 1) * 2))
	application_ptr := &u16(nil)
	if is_windows_batch_file(p.filename) {
		comspec :: getenv_or('ComSpec', 'C:\\Windows\\System32\\cmd.exe', t)
		application_ptr = comspec.to_wide()
		to_be_freed << &void(application_ptr)
	}

	creation_flags := if p.create_no_window {
		c_create_no_window
	} else {
		c_normal_priority_class
	}
	if p.use_pgroup {
		creation_flags = creation_flags | c_create_new_process_group
	}

	work_folder_ptr := &u16(nil)
	if p.work_folder != '' {
		work_folder_ptr = p.work_folder.to_wide()
		to_be_freed << &void(work_folder_ptr)
	}

	env_block := []u16{}
	if p.env.len > 0 {
		env_ptr := &u16(nil)

		for e in p.env {
			// e should in `ABC=123` format
			env_ptr = e.to_wide()
			if env_ptr == nil {
				continue
			}
			i := 0
			for {
				character :: env_ptr[i]
				if character == 0 {
					break
				}
				env_block << character
				i++
			}
			env_block << u16(0)
			to_be_freed << &void(env_ptr)
		}
		env_block << u16(0)
		creation_flags = creation_flags | c_create_unicode_environment
	}
	defer(fn) {
		env_block.free()
	}

	env_block_ptr := if env_block.len > 0 { env_block.data } else { &void(nil) }
	create_process_ok := CreateProcessW(application_ptr, &u16(&wdata.command_line[0]), nil, nil, 1, u32(creation_flags), env_block_ptr, work_folder_ptr, &start_info, &wdata.proc_info) != 0
	failed_cfn_report_error(create_process_ok, 'CreateProcess')
	if p.use_stdio_ctl {
		close_valid_handle(&wdata.child_stdin_read)
		close_valid_handle(&wdata.child_stdout_write)
		close_valid_handle(&wdata.child_stderr_write)
	}
	p.pid = int(wdata.proc_info.dw_process_id)
	return p.pid
}

fn (p &Process) win_stop_process() {
	wdata :: &WProcess(p.wdata)
	NtSuspendProcess(wdata.proc_info.h_process)
}

fn (p &Process) win_resume_process() {
	wdata :: &WProcess(p.wdata)
	NtResumeProcess(wdata.proc_info.h_process)
}

fn (p &Process) win_kill_process() {
	wdata :: &WProcess(p.wdata)
	TerminateProcess(wdata.proc_info.h_process, 3)
}

fn (p &Process) win_term_process() {
	p.win_kill_process()
}

fn (p &Process) win_kill_pgroup() {
	wdata :: &WProcess(p.wdata)
	GenerateConsoleCtrlEvent(u32(c_ctrl_break_event), wdata.proc_info.dw_process_id)
	Sleep(20)
	TerminateProcess(wdata.proc_info.h_process, 3)
}

fn (p &Process) win_wait() {
	exit_code := u32(1)
	wdata := &WProcess(p.wdata)
	if p.wdata != nil {
		WaitForSingleObject(wdata.proc_info.h_process, c_infinite)
		GetExitCodeProcess(wdata.proc_info.h_process, &exit_code)
		close_valid_handle(&wdata.child_stdin_read)
		close_valid_handle(&wdata.child_stdout_write)
		close_valid_handle(&wdata.child_stderr_write)
		close_valid_handle(&wdata.proc_info.h_process)
		close_valid_handle(&wdata.proc_info.h_thread)
	}
	p.status = .exited
	p.code = int(exit_code)
}

fn (p &Process) win_wait_timeout(timeout_ms int) bool {
	if p.wdata == nil {
		return true
	}
	wdata :: &WProcess(p.wdata)
	if WaitForSingleObject(wdata.proc_info.h_process, u32(timeout_ms)) != c_wait_object_0 {
		return false
	}
	p.win_wait()
	return true
}

fn (p &Process) win_close_stdin() {
	if p.wdata == nil {
		return
	}
	wdata :: &WProcess(p.wdata)
	close_valid_handle(&wdata.child_stdin_write)
}

fn (p &Process) win_is_alive() bool {
	exit_code := u32(0)
	wdata :: &WProcess(p.wdata)
	GetExitCodeProcess(wdata.proc_info.h_process, &exit_code)
	if exit_code == c_still_active {
		return true
	}
	return false
}

///////////////

fn (p &Process) win_write_string(idx int, _s string) {
	wdata :: &WProcess(p.wdata)
	if wdata == nil || idx != 0 {
		return
	}
	rhandle := wdata.child_stdin_write
	if rhandle == nil {
		return
	}
	bytes_write := u32(0)
	WriteFile(rhandle, _s.str, _s.len, &bytes_write, nil)
}

// WinReadStringRetRes is the string `win_read_string` read and its byte count.
struct WinReadStringRetRes {
	s          string
	bytes_read int
}

fn (p &Process) win_read_string(idx int, _maxbytes int, a mem.Allocator) WinReadStringRetRes {
	alloc :: __pick_allocator(a, context.@allocator)
	wdata :: &WProcess(p.wdata)
	if wdata == nil {
		return WinReadStringRetRes{
			s:          ''.clone(alloc)
			bytes_read: 0
		}
	}
	rhandle := &u32(nil)
	if idx == 1 {
		rhandle = wdata.child_stdout_read
	}
	if idx == 2 {
		rhandle = wdata.child_stderr_read
	}
	if rhandle == nil {
		return WinReadStringRetRes{
			s:          ''.clone(alloc)
			bytes_read: 0
		}
	}
	bytes_avail := u32(0)
	if PeekNamedPipe(rhandle, nil, 0, nil, &bytes_avail, nil) == 0 {
		return WinReadStringRetRes{
			s:          ''.clone(alloc)
			bytes_read: 0
		}
	}
	if bytes_avail == 0 {
		return WinReadStringRetRes{
			s:          ''.clone(alloc)
			bytes_read: 0
		}
	}

	bytes_read := u32(0)
	buf := []u8{len: int(bytes_avail) + 300, @allocator: alloc}
	ReadFile(rhandle, &buf[0], u32(buf.cap), &bytes_read, nil)
	buf.len = int(bytes_read)
	res :: __bytes_to_string(buf, alloc)
	buf.free()
	return WinReadStringRetRes{
		s:          res
		bytes_read: int(bytes_read)
	}
}

fn (p &Process) win_is_pending(idx int) bool {
	wdata :: &WProcess(p.wdata)
	if wdata == nil {
		return false
	}
	rhandle := &u32(nil)
	if idx == 1 {
		rhandle = wdata.child_stdout_read
	}
	if idx == 2 {
		rhandle = wdata.child_stderr_read
	}
	if rhandle == nil {
		return false
	}
	bytes_avail := u32(0)
	if PeekNamedPipe(rhandle, nil, 0, nil, &bytes_avail, nil) != 0 {
		return bytes_avail > 0
	}
	return false
}

fn (p &Process) win_slurp(idx int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	wdata := &WProcess(p.wdata)
	if wdata == nil {
		return ''.clone(alloc)
	}
	rhandle := &u32(nil)
	if idx == 1 {
		rhandle = wdata.child_stdout_read
	}
	if idx == 2 {
		rhandle = wdata.child_stderr_read
	}
	if rhandle == nil {
		return ''.clone(alloc)
	}
	bytes_read := u32(0)
	buf := [4096]u8{}
	read_data := strings.new_builder(1024, alloc)
	for {
		result := false
		result = ReadFile(rhandle, &buf[0], 1000, &bytes_read, nil) != 0
		read_data.write_ptr(&buf[0], int(bytes_read))
		if result == false || int(bytes_read) == 0 {
			break
		}
	}
	soutput :: read_data.clone(alloc)
	read_data.free()
	//	if idx == 1 {
	//		close_valid_handle(&wdata.child_stdout_read)
	//	}
	//	if idx == 2 {
	//		close_valid_handle(&wdata.child_stderr_read)
	//	}
	return soutput
}
