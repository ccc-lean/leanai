import World.Animate

/-- `animate` 執行檔的進入點（root 必須在 lib 之外，才能以原生模式連結）。 -/
def main (args : List String) : IO Unit := World.Animate.main args
