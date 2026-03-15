# NOTES

## V version
V v0.5.0 edd4a7129fa45c0bb5d5923b5b1a64cb5053ce46

## Ideas

Parallel processing could be done by parsing top-level `$load` and `$import` statements in entry file(s),
resulting in a list of files for the *initial* compile - these could be processed in threads and
their `facts` merged somehow. Each file could be parsed for *all* top-level types via `p.parse_types`.
Then parse files normally, this ensures all types are known in a normal parse mode.

## TODO semi-important

rename alloc_expr/stmt -> make_expr/stmt

use flat AST run-through, if possible, instead of:
* usage_collect_cb
* fill_struct_init_defaults_cb
