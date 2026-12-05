import Lake
open Lake DSL

package world

@[default_target]
lean_lib World

lean_exe world where
  root := `Main
