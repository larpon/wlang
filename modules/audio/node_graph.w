// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import async

// NodeProcessFn processes `pcm_frames` frames from the input bus buffers `inputs` to the output bus buffers `outputs`.
// All buffers are interleaved `f32` of the channel count of their bus.
// NOTE: callback runs on *audio thread*
pub alias NodeProcessFn = fn (node &Node, inputs &&f32, outputs &&f32, pcm_frames int)

// NodeFreeFn frees the state of a node before the node itself is freed.
pub alias NodeFreeFn = fn (node &Node)

pub enum NodeState {
	started
	stopped
}

@[params]
pub struct NodeConfig {
	input_bus_count  int = 1
	output_bus_count int = 1
	input_channels   [c_max_node_bus_count]int
	output_channels  [c_max_node_bus_count]int
	process          NodeProcessFn = nil // `nil` results in input bus 0 being copied to output bus 0
	on_free          NodeFreeFn = nil
	user_data        &void
	continuous       bool // processed without attached inputs for generators and effect tails
	silent_output    bool // processed with silent output for analyzers and recorders
	metering         bool // measure the peak of output bus 0 per block
	is_sink          bool // pull all blocks for recorders even if not attached to endpoint
	initial_state    NodeState = .started
	label            string
}

struct OutputRef {
	node &Node
	bus  int
}

struct InputBus {
	channels int
	sources  []OutputRef
	buffer   &f32
}

struct OutputBus {
	channels   int
	volume     f32 = f32(1.0)
	target     &Node
	target_bus int
	buffer     &f32
}

// Node is a processing unit of a `NodeGraph` with input and output buses
// Output buses attach to input buses of other nodes.
// One input bus will mix all outputs attached.
pub struct Node {
	graph       &NodeGraph
	config      NodeConfig
	state       NodeState
	inputs      [c_max_node_bus_count]InputBus
	outputs     [c_max_node_bus_count]OutputBus
	input_ptrs  [c_max_node_bus_count]&f32
	output_ptrs [c_max_node_bus_count]&f32
	buffer      []f32
	cycle       u64
	is_active   bool // outputs of current cycle
	local_time  i64
	start_time  i64 = -1 // graph time to start at or `-1` if unset
	stop_time   i64 = -1 // graph time to stop at or `-1` if unset
	peaks       [c_max_channels]f32
	user_data   &void
}

// NodeGraphConfig configures `new_node_graph`.
@[params]
pub struct NodeGraphConfig {
	channels    int = c_default_channels
	sample_rate int = c_default_sample_rate
	allocator   mem.Allocator
}

// NodeGraph is a graph of `Node`s
// Use `read` to get frames of the graph from endpoint node.
pub struct NodeGraph {
	channels    int
	sample_rate int
	endpoint    &Node
	nodes       []&Node
	time        i64
	cycle       u64
	mutex       async.Mutex
	allocator   mem.Allocator
}

// new_node_graph returns a heap allocated graph of `cfg`.
pub fn new_node_graph(cfg NodeGraphConfig) !&NodeGraph {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 {
		return error('audio: unsupported graph format ${cfg.channels} channels at ${cfg.sample_rate} Hz'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	g := &NodeGraph{
		channels:    cfg.channels
		sample_rate: cfg.sample_rate
		endpoint:    nil
		nodes:       []&Node{@allocator: alloc}
		mutex:       async.make_mutex(alloc)
		allocator:   alloc
		@allocator:  alloc
	}
	g.endpoint = g.new_node(label: 'endpoint', continuous: true) or {
		g.free()
		return err
	}
	return g
}

// free frees `g` and all child nodes.
pub fn (g &NodeGraph) free() {
	for g.nodes.len > 0 {
		g.nodes[g.nodes.len - 1].free()
	}
	alloc :: g.allocator
	g.nodes.free()
	g.mutex.destroy()
	alloc.free(g)
}

// lock locks `g` so the audio thread stops reading until `unlock`.
// Useful for makeing several changes to the graph at once.
pub fn (g &NodeGraph) lock() {
	g.mutex.lock()
}

// unlock unlocks `g`.
pub fn (g &NodeGraph) unlock() {
	g.mutex.unlock()
}

// get_endpoint returns endpoint node whose output is the output of `g`.
pub fn (g &NodeGraph) get_endpoint() &Node {
	return g.endpoint
}

// get_time returns time of `g` in frames.
pub fn (g &NodeGraph) get_time() i64 {
	return g.time
}

// set_time sets time of `g` to `time` frames.
pub fn (g &NodeGraph) set_time(time i64) {
	g.time = time
}

// get_channels returns channel count of the output of `g`.
pub fn (g &NodeGraph) get_channels() int {
	return g.channels
}

// get_sample_rate returns sample rate of `g`.
pub fn (g &NodeGraph) get_sample_rate() int {
	return g.sample_rate
}

// new_node returns a `cfg` configured heap allocated `Node`. `Node` does not have any attachments.
pub fn (g &NodeGraph) new_node(cfg NodeConfig) !&Node {
	if cfg.input_bus_count < 0 || cfg.input_bus_count > c_max_node_bus_count || cfg.output_bus_count < 0
		|| cfg.output_bus_count > c_max_node_bus_count {
		return error('audio: unsupported bus counts ${cfg.input_bus_count} in, ${cfg.output_bus_count} out'@error)
	}
	alloc :: g.allocator
	n := &Node{
		graph:      g
		config:     cfg
		state:      cfg.initial_state
		user_data:  cfg.user_data
		@allocator: alloc
	}
	total := 0
	for b in 0..cfg.input_bus_count {
		channels :: if cfg.input_channels[b] == 0 { g.channels } else { cfg.input_channels[b] }
		if channels < 1 || channels > c_max_channels {
			alloc.free(n)
			return error('audio: unsupported input channel count ${channels}'@error)
		}
		n.inputs[b] = InputBus{
			channels: channels
			sources:  []OutputRef{@allocator: alloc}
			buffer:   nil
		}
		total += channels
	}
	for b in 0..cfg.output_bus_count {
		channels :: if cfg.output_channels[b] == 0 { g.channels } else { cfg.output_channels[b] }
		if channels < 1 || channels > c_max_channels {
			alloc.free(n)
			return error('audio: unsupported output channel count ${channels}'@error)
		}
		n.outputs[b] = OutputBus{
			channels: channels
			target:   nil
			buffer:   nil
		}
		total += channels
	}
	n.buffer = []f32{len: total * c_block_pcm_frames, @allocator: alloc}
	offset := 0
	for b in 0..cfg.input_bus_count {
		n.inputs[b].buffer = &n.buffer[offset]
		offset += n.inputs[b].channels * c_block_pcm_frames
	}
	for b in 0..cfg.output_bus_count {
		n.outputs[b].buffer = &n.buffer[offset]
		offset += n.outputs[b].channels * c_block_pcm_frames
	}
	g.mutex.lock()
	g.nodes << n
	g.mutex.unlock()
	return n
}

// free frees `n`.
pub fn (n &Node) free() {
	g := n.graph
	g.mutex.lock()
	for b in 0..n.config.output_bus_count {
		n.detach_locked(b)
	}
	for b in 0..n.config.input_bus_count {
		for src in n.inputs[b].sources {
			src.node.outputs[src.bus].target = nil
		}
		n.inputs[b].sources.free()
	}
	for i, other in g.nodes {
		if other == n {
			g.nodes.delete(i)
			break
		}
	}
	if g.endpoint == n {
		g.endpoint = nil
	}
	g.mutex.unlock()
	if n.config.on_free != nil {
		n.config.on_free(n)
	}
	n.buffer.free()
	g.allocator.free(n)
}

// attach_output_bus attaches output bus `bus` of `n` to input bus `target_bus` of `target`.
pub fn (n &Node) attach_output_bus(bus int, target &Node, target_bus int) ! {
	if bus < 0 || bus >= n.config.output_bus_count {
		return error('audio: no output bus ${bus}'@error)
	}
	if target_bus < 0 || target_bus >= target.config.input_bus_count {
		return error('audio: no input bus ${target_bus} of the target node'@error)
	}
	if n.outputs[bus].channels != target.inputs[target_bus].channels {
		out_channels :: n.outputs[bus].channels
		in_channels :: target.inputs[target_bus].channels
		return error('audio: ${out_channels} output channels do not match ${in_channels} input channels'@error)
	}
	g := n.graph
	g.mutex.lock()
	n.detach_locked(bus)
	n.outputs[bus].target = target
	n.outputs[bus].target_bus = target_bus
	target.inputs[target_bus].sources << OutputRef{
		node: n
		bus:  bus
	}
	g.mutex.unlock()
}

// attach attaches output bus 0 of `n` to input bus 0 of `target`.
pub fn (n &Node) attach(target &Node) ! {
	n.attach_output_bus(0, target, 0)!
}

// detach_output_bus detaches output bus `bus` of `n`.
pub fn (n &Node) detach_output_bus(bus int) {
	n.graph.mutex.lock()
	n.detach_locked(bus)
	n.graph.mutex.unlock()
}

// detach_all_output_buses detaches all output buses of `n`.
pub fn (n &Node) detach_all_output_buses() {
	n.graph.mutex.lock()
	for b in 0..n.config.output_bus_count {
		n.detach_locked(b)
	}
	n.graph.mutex.unlock()
}

fn (n &Node) detach_locked(bus int) {
	target := n.outputs[bus].target
	if target == nil {
		return
	}
	sources := &target.inputs[n.outputs[bus].target_bus].sources
	for i, src in sources {
		if src.node == n && src.bus == bus {
			sources.delete(i)
			break
		}
	}
	n.outputs[bus].target = nil
}

// attached_node returns node output bus `bus` of `n` is attached to, or `nil`.
pub fn (n &Node) attached_node(bus int) &Node {
	return n.outputs[bus].target
}

// input_bus_count returns input bus count of `n`.
pub fn (n &Node) input_bus_count() int {
	return n.config.input_bus_count
}

// output_bus_count returns output bus count of `n`.
pub fn (n &Node) output_bus_count() int {
	return n.config.output_bus_count
}

// input_channels returns channel count of input bus `bus`.
pub fn (n &Node) input_channels(bus int) int {
	return n.inputs[bus].channels
}

// output_channels returns channel count of output bus `bus`.
pub fn (n &Node) output_channels(bus int) int {
	return n.outputs[bus].channels
}

// has_input returns `true` if something is attached to input bus `bus`.
pub fn (n &Node) has_input(bus int) bool {
	return n.inputs[bus].sources.len > 0
}

// set_output_bus_volume sets volume of output bus `bus`.
pub fn (n &Node) set_output_bus_volume(bus int, volume f32) {
	n.outputs[bus].volume = volume
}

// output_bus_volume returns volume of output bus `bus`.
pub fn (n &Node) output_bus_volume(bus int) f32 {
	return n.outputs[bus].volume
}

// set_state sets `n` to started or stopped now and clears its scheduled times.
pub fn (n &Node) set_state(state NodeState) {
	n.start_time = -1
	n.stop_time = -1
	n.state = state
}

// get_state returns play state of `n`.
pub fn (n &Node) get_state() NodeState {
	return n.state
}

// is_playing returns `true` if `n` is started and its start time has passed.
pub fn (n &Node) is_playing() bool {
	return n.state == .started && (n.start_time < 0 || n.start_time <= n.graph.time)
}

// set_start_time sets start of `n` to graph time `time` with sample accuracy.
pub fn (n &Node) set_start_time(time i64) {
	n.start_time = time
	n.state = .started
}

// set_stop_time sets stop of `n` to graph time `time` with sample accuracy.
pub fn (n &Node) set_stop_time(time i64) {
	n.stop_time = time
}

// get_time returns frames `n` has processed.
pub fn (n &Node) get_time() i64 {
	return n.local_time
}

// set_time sets frames `n` has processed.
pub fn (n &Node) set_time(time i64) {
	n.local_time = time
}

// peak returns peak of channel `ch` of output bus 0 in the last block.
// NOTE: `metering` must be set to `true`
pub fn (n &Node) peak(ch int) f32 {
	return n.peaks[ch]
}

// label returns label of `n`.
pub fn (n &Node) label() string {
	return n.config.label
}

// read reads `pcm_frames` rendered frames of `g` into `dst` as interleaved `f32` of the graph channel count.
pub fn (g &NodeGraph) read(dst &f32, pcm_frames int) {
	g.mutex.lock()
	done := 0
	for done < pcm_frames {
		chunk :: if pcm_frames - done < c_block_pcm_frames { pcm_frames - done } else { c_block_pcm_frames }
		g.cycle++
		out := &dst[done * g.channels]
		if g.endpoint != nil && g.endpoint.pull(g.cycle, chunk) {
			copy_f32(out, g.endpoint.outputs[0].buffer, i64(chunk * g.channels))
		} else {
			silence_f32(out, i64(chunk * g.channels))
		}
		for n in g.nodes {
			if n.config.is_sink {
				n.pull(g.cycle, chunk)
			}
		}
		g.time += i64(chunk)
		done += chunk
	}
	g.mutex.unlock()
}

// pull pulls the outputs of `n` once per cycle and returns `true` if they have sound.
fn (n &Node) pull(cycle u64, pcm_frames int) bool {
	if n.cycle == cycle {
		return n.is_active
	}
	n.cycle = cycle
	n.is_active = false
	g := n.graph
	if n.state == .stopped {
		return false
	}
	begin := 0
	end := pcm_frames
	if n.start_time >= 0 {
		if n.start_time >= g.time + i64(pcm_frames) {
			return false
		}
		if n.start_time > g.time {
			begin = int(n.start_time - g.time)
		}
	}
	stops := false
	if n.stop_time >= 0 && n.stop_time < g.time + i64(pcm_frames) {
		stops = true
		end = if n.stop_time > g.time { int(n.stop_time - g.time) } else { 0 }
	}
	any_source := false
	for b in 0..n.config.input_bus_count {
		input := &n.inputs[b]
		silence_f32(input.buffer, i64(pcm_frames * input.channels))
		for src in input.sources {
			if src.node.pull(cycle, pcm_frames) {
				out_bus :: &src.node.outputs[src.bus]
				mix_f32(input.buffer, out_bus.buffer, i64(pcm_frames * input.channels), out_bus.volume)
			}
			any_source = true
		}
	}
	if stops {
		n.state = .stopped
		n.stop_time = -1
	}
	if end <= begin || (n.config.input_bus_count > 0 && !any_source && !n.config.continuous) {
		return false
	}
	for b in 0..n.config.output_bus_count {
		output := &n.outputs[b]
		if begin > 0 || end < pcm_frames {
			silence_f32(output.buffer, i64(pcm_frames * output.channels))
		}
		n.output_ptrs[b] = &output.buffer[begin * output.channels]
	}
	for b in 0..n.config.input_bus_count {
		n.input_ptrs[b] = &n.inputs[b].buffer[begin * n.inputs[b].channels]
	}
	if n.config.process != nil {
		n.config.process(n, &n.input_ptrs[0], &n.output_ptrs[0], end - begin)
	} else if n.config.input_bus_count > 0 && n.config.output_bus_count > 0 {
		copy_f32(n.output_ptrs[0], n.input_ptrs[0], i64((end - begin) * n.outputs[0].channels))
	}
	n.local_time += i64(end - begin)
	if n.config.metering && n.config.output_bus_count > 0 {
		for ch in 0..n.outputs[0].channels {
			n.peaks[ch] = peak_f32(n.outputs[0].buffer, pcm_frames, n.outputs[0].channels, ch)
		}
	}
	if n.config.silent_output {
		return false
	}
	n.is_active = true
	return true
}
