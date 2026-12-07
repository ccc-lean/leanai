import Lake
open Lake DSL

package nn

require lib from "../lib"
require tensor from "../tensor"

@[default_target]
lean_lib NN

lean_exe gpt where
  root := `GptMain

lean_exe mnist where
  root := `MnistMain
