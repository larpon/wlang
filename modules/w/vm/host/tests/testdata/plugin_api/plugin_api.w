// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Plugin is the functions table teh test plugin returns.
// Plugin should be shared between W VM host and the plugin :)
pub struct Plugin {
	name     string
	version  int
	describe fn (req &Request) !Describe = nil
	fail     fn (req &Request) !Describe = nil
	crash    fn (req &Request) !Describe = nil
	check    fn (req &Request) !Describe = nil
}

pub enum Level {
	low
	high
}

pub struct Request {
	app_name string
	archs    []string
	count    int
}

pub struct Flag {
	name  string
	help  string
	level Level
}

pub struct Describe {
	title   string
	is_ok   bool
	tags    []string
	flags   []Flag
	nested  Flag
	numbers [3]int
}
