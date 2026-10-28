// w:fmt off
libc :: $system_library 'libc'
struct Point { x int; y int }
p :Point: $foreign libc fn 'get_point'
p
