// w:fmt off
libm :: $system_library 'libm'
fn pow(x f64, y f64) f64 $foreign libm 'pow' // <- Should error: symbol matches ident
