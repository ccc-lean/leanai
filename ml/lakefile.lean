import Lake
open Lake DSL

package ml

require rplot from "../rplot"
require rstat from "../rstat"
require tensor from "../tensor"
require lib from "../lib"

@[default_target]
lean_lib ML
