import Lake
open Lake DSL

package «Leanai» where
  version := v!"0.1.0"

require lib from "lib"
require tensor from "tensor"
require complex from "complex"
require rstat from "rstat"
require nn from "nn"
require rplot from "rplot"
require ml from "ml"
require world from "world"

@[default_target]
lean_lib «Leanai» where
