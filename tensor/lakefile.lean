import Lake
open Lake DSL

package tensor

require complex from "../complex"
require lib from "../lib"

@[default_target]
lean_lib Tensor
