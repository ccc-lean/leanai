import Expert.Core

open Expert

/-! ## 例一：家族關係（遞迴規則與多解） -/

def familyKB : KB := {
  rules := [
    fact "p1" "parent" [c "alice", c "bob"],
    fact "p2" "parent" [c "bob", c "carol"],
    fact "p3" "parent" [c "carol", c "dave"],
    rule "a1" "ancestor" [v "X", v "Y"] [lit "parent" [v "X", v "Y"]],
    rule "a2" "ancestor" [v "X", v "Z"]
      [lit "parent" [v "X", v "Y"], lit "ancestor" [v "Y", v "Z"]]
  ]
}

#eval (query familyKB (lit "ancestor" [c "alice", v "Who"])).map (fun r => (showLit r.1, r.2))
#eval (query familyKB (lit "ancestor" [v "A", c "dave"])).map (fun r => showLit r.1)
#eval (query familyKB (lit "ancestor" [c "dave", v "Who"])).length  -- 0：沒有解

/-! ## 例二：動物辨識（專家系統，可詢問使用者） -/

def animalKB : KB := {
  rules := [
    rule "m1" "mammal" [v "X"] [lit "has_hair" [v "X"]],
    rule "m2" "mammal" [v "X"] [lit "gives_milk" [v "X"]],
    rule "b1" "bird" [v "X"] [lit "has_feathers" [v "X"]],
    rule "c1" "carnivore" [v "X"] [lit "mammal" [v "X"], lit "eats_meat" [v "X"]],
    rule "ch1" "cheetah" [v "X"]
      [lit "carnivore" [v "X"], lit "has_tawny_color" [v "X"], lit "has_dark_spots" [v "X"]],
    rule "t1" "tiger" [v "X"]
      [lit "carnivore" [v "X"], lit "has_tawny_color" [v "X"], lit "has_black_stripes" [v "X"]]
  ],
  askable := ["has_hair", "gives_milk", "has_feathers", "eats_meat",
              "has_tawny_color", "has_dark_spots", "has_black_stripes"],
  answers := [
    (lit "has_hair" [c "sam"], true),
    (lit "gives_milk" [c "sam"], true),
    (lit "eats_meat" [c "sam"], true),
    (lit "has_tawny_color" [c "sam"], true),
    (lit "has_dark_spots" [c "sam"], true),
    (lit "has_black_stripes" [c "sam"], false),
    (lit "has_feathers" [c "sam"], false)
  ]
}

#eval (query animalKB (lit "cheetah" [c "sam"])).map (fun r => (showLit r.1, r.2))
#eval (query animalKB (lit "tiger" [c "sam"])).length     -- 0：缺少條紋
#eval (query animalKB (lit "bird" [c "sam"])).length      -- 0：沒有羽毛
