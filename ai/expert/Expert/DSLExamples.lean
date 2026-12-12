import Expert.DSL

expert Family where
  fact parent(alice, bob)
  fact parent(bob, carol)
  fact parent(carol, dave)
  rule ancestor(X, Y) if parent(X, Y)
  rule ancestor(X, Z) if parent(X, Y), ancestor(Y, Z)
end

#query Family ancestor(alice, Who)
#query Family ancestor(Who, dave)

expert Zoo where
  rule mammal(X) if has_hair(X)
  rule mammal(X) if gives_milk(X)
  rule carnivore(X) if mammal(X), eats_meat(X)
  rule cheetah(X) if carnivore(X), has_tawny_color(X), has_dark_spots(X)
  rule tiger(X) if carnivore(X), has_tawny_color(X), has_black_stripes(X)
  ask has_hair, gives_milk, eats_meat, has_tawny_color, has_dark_spots, has_black_stripes
  answer has_hair(sam) yes
  answer eats_meat(sam) yes
  answer has_tawny_color(sam) yes
  answer has_dark_spots(sam) yes
  answer has_black_stripes(sam) no
end

#query Zoo cheetah(sam)
#query Zoo tiger(sam)
