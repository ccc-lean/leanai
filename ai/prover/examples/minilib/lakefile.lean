import Lake
open Lake DSL

/-- llm_prove × lean-minilib 範例的獨立 package。

刻意不放進 leanai 主 lakefile：leanai 預設 build 不應依賴
sibling repo lean-minilib 是否存在。此 package 以相對路徑同時
require 兩邊——VM 與 Mac 佈局相同（`muse/lean/{leanai,lean-minilib}`），
故 `../../../..` = leanai 根、`../../../../../lean-minilib` = minilib 根。 -/
package «prover-minilib-examples»

require leanai from "../../../.."
require minilib from "../../../../../lean-minilib"

@[default_target]
lean_lib MinilibExamples where
  srcDir := "."
