import RPlot

open RPlot

def main : IO Unit := do
  -- 1. 不同 pch 與 cex 的散佈圖（三組資料、三種形狀）
  let xs1 : Array Float := #[1.0, 2.0, 3.0, 4.0]
  let ys1 : Array Float := #[2.0, 4.1, 5.9, 8.2]
  let xs2 : Array Float := #[1.0, 2.0, 3.0, 4.0]
  let ys2 : Array Float := #[1.0, 2.2, 2.8, 4.1]
  let xs3 : Array Float := #[1.0, 2.0, 3.0, 4.0]
  let ys3 : Array Float := #[3.0, 3.2, 3.1, 3.3]
  let p1 := plot xs1 ys1 "p" "pch 形狀與 cex 大小" "x" "y" (rainbow 3)[0]! (pch := 16) (cex := 1.5)
  let p1 := points p1 xs2 ys2 (rainbow 3)[1]! (pch := 17) (cex := 1.5)
  let p1 := points p1 xs3 ys3 (rainbow 3)[2]! (pch := 0) (cex := 1.5)
  savePlot p1 "examples/pch_demo.svg"
  -- 2. lty 線型與 lwd 線寬
  let p2 := plot xs1 ys1 "l" "lty 線型與 lwd 線寬" "x" "y" "black" (lty := 1) (lwd := 2)
  let p2 := lines p2 xs2 ys2 "red" 2 2
  let p2 := lines p2 xs3 ys3 "blue" 3 2
  let p2 := abline p2 0 1 "gray" 4 1
  savePlot p2 "examples/lty_demo.svg"
  IO.println "已輸出 examples/pch_demo.svg 與 examples/lty_demo.svg"
