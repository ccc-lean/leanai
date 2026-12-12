import Lib.DateTime

/-
  DateTimeCheck — Lib.DateTime 測試。
  執行：lake env lean --run lib/tests/DateTimeCheck.lean
-/

open Lib.DateTime

def main : IO UInt32 := do
  let checksRef ← IO.mkRef (#[] : Array (String × Bool))
  let check : String → Bool → IO Unit := fun name cond =>
    checksRef.modify (·.push (name, cond))
  let d (y : Int) (m dd : Nat) : Date := (Date.mk? y m dd).get!
  let dt (y : Int) (m dd h mi s : Nat) (us : Nat := 0) : DateTime :=
    (DateTime.mk? y m dd h mi s us).get!

  -- 驗證建構
  check "mk? valid" (Date.mk? 2026 12 12).isSome
  check "mk? month 13 rejected" (Date.mk? 2026 13 1).isNone
  check "mk? Feb 29 leap ok" (Date.mk? 2024 2 29).isSome
  check "mk? Feb 29 non-leap rejected" (Date.mk? 2023 2 29).isNone
  check "mk? Feb 29 1900 rejected" (Date.mk? 1900 2 29).isNone
  check "mk? Feb 29 2000 ok" (Date.mk? 2000 2 29).isSome
  check "mk? Apr 31 rejected" (Date.mk? 2026 4 31).isNone
  check "Time.mk? 24h rejected" (Time.mk? 24 0 0).isNone
  check "Time.mk? microsecond bound" (Time.mk? 0 0 0 1000000).isNone

  -- 曆法
  check "isLeapYear 2000" (isLeapYear 2000)
  check "isLeapYear 1900 false" (!isLeapYear 1900)
  check "daysInMonth Feb leap" (daysInMonth 2024 2 == 29)
  check "epoch days" ((d 1970 1 1).toDays == 0)
  check "ordinal epoch" ((d 1970 1 1).toOrdinal == 719163)
  check "ordinal 0001-01-01" ((d 1 1 1).toOrdinal == 1)
  check "fromOrdinal roundtrip"
    (Date.fromOrdinal (d 2026 12 12).toOrdinal == d 2026 12 12)
  check "civil roundtrip pre-epoch"
    (Date.fromDays (d 1900 3 1).toDays == d 1900 3 1)
  check "weekday epoch Thu=3" ((d 1970 1 1).weekday == 3)
  check "weekday 2026-12-12 Sat=5" ((d 2026 12 12).weekday == 5)
  check "dayOfYear Dec31 leap" ((d 2024 12 31).dayOfYear == 366)
  check "dayOfYear Mar1 non-leap" ((d 2023 3 1).dayOfYear == 60)

  -- 算術
  check "date + days" (d 2026 12 31 + TimeDelta.ofDays 1 == d 2027 1 1)
  check "date - date" (d 2027 1 1 - d 2026 12 31 == TimeDelta.ofDays 1)
  check "date + timedelta floor days"
    (d 2026 1 1 + TimeDelta.ofHours 25 == d 2026 1 2)
  check "date + negative timedelta floor"
    (d 2026 1 2 + TimeDelta.ofHours (-1) == d 2026 1 1)
  check "datetime + timedelta carry"
    (dt 2026 12 12 23 59 59 + TimeDelta.ofSeconds 2 == dt 2026 12 13 0 0 1)
  check "datetime - datetime"
    (dt 2026 12 13 0 0 1 - dt 2026 12 12 23 59 59 == TimeDelta.ofSeconds 2)
  check "timedelta normalize neg"
    (let td := TimeDelta.ofHours (-1)
     td.days == -1 && td.seconds == 82800 && td.microseconds == 0)
  check "timedelta make mixed"
    (TimeDelta.make (days := 1) (hours := 2) (minutes := 3) ==
      TimeDelta.ofMinutes (1440 + 123))
  check "timedelta mul" (TimeDelta.ofHours 2 * 3 == TimeDelta.ofHours 6)
  check "timedelta neg" (-TimeDelta.ofDays 1 == TimeDelta.ofDays (-1))
  check "timedelta toString"
    (toString (TimeDelta.make (days := 1) (hours := 2) (minutes := 3) (seconds := 4))
      == "1 day, 2:03:04")
  check "date ord" (d 2026 1 1 < d 2026 1 2 && d 2026 1 2 ≤ d 2026 1 2)
  check "datetime ord" (dt 2026 1 1 0 0 0 < dt 2026 1 1 0 0 1)

  -- timestamp / 時區
  check "timestamp epoch" ((dt 1970 1 1 0 0 0).toTimestamp == 0.0)
  check "timestamp known"
    ((dt 2026 12 12 0 0 0).toTimestampMicros == 1797033600000000)
  check "fromTimestamp roundtrip"
    (DateTime.fromTimestamp (dt 2026 12 12 9 53 30).toTimestamp
      == dt 2026 12 12 9 53 30)
  check "fromTimestamp negative"
    (DateTime.fromTimestamp (-1.0) == dt 1969 12 31 23 59 59)
  check "taipei offset"
    ((dt 2026 12 12 1 53 0).toOffset TzOffset.taipei == dt 2026 12 12 9 53 0)
  check "fromOffset inverse"
    ((dt 2026 12 12 9 53 0).fromOffset TzOffset.taipei == dt 2026 12 12 1 53 0)

  -- ISO 格式化/解析
  check "date iso" ((d 2026 12 12).toIsoString == "2026-12-12")
  check "date iso pad year" ((d 42 1 2).toIsoString == "0042-01-02")
  check "datetime iso micros"
    ((dt 2026 12 12 9 53 30 123456).toIsoString == "2026-12-12T09:53:30.123456")
  check "parseIso date"
    (DateTime.parseIso "2026-12-12" == some (dt 2026 12 12 0 0 0))
  check "parseIso space sep"
    (DateTime.parseIso "2026-12-12 09:53" == some (dt 2026 12 12 9 53 0))
  check "parseIso Z"
    (DateTime.parseIso "2026-12-12T09:53:00Z" == some (dt 2026 12 12 9 53 0))
  check "parseIso offset to UTC"
    (DateTime.parseIso "2026-12-12T09:53:00+08:00" == some (dt 2026 12 12 1 53 0))
  check "parseIso frac"
    (DateTime.parseIso "2026-12-12T09:53:00.5" == some (dt 2026 12 12 9 53 0 500000))
  check "parseIso invalid rejected" (DateTime.parseIso "2026-13-40T99:99").isNone
  check "iso offset format"
    ((dt 2026 12 12 9 53 0).toIsoStringOffset TzOffset.taipei
      == "2026-12-12T09:53:00+08:00")
  check "iso roundtrip"
    (DateTime.parseIso (dt 2026 12 12 9 53 30 42).toIsoString
      == some (dt 2026 12 12 9 53 30 42))

  -- strftime / strptime
  check "strftime basic"
    ((dt 2026 12 12 9 53 30).strftime "%Y-%m-%d %H:%M:%S" == "2026-12-12 09:53:30")
  check "strftime names"
    ((dt 2026 12 12 9 53 30).strftime "%A %a %B %b" == "Saturday Sat December Dec")
  check "strftime 12h PM"
    ((dt 2026 12 12 15 4 5).strftime "%I:%M %p" == "03:04 PM")
  check "strftime 12h midnight"
    ((dt 2026 12 12 0 4 5).strftime "%I %p" == "12 AM")
  check "strftime doy micros"
    ((dt 2024 12 31 0 0 0 7).strftime "%j %f" == "366 000007")
  check "strftime percent" ((dt 2026 1 1 0 0 0).strftime "100%%" == "100%")
  check "strptime basic"
    (DateTime.strptime "2026-12-12 09:53:30" "%Y-%m-%d %H:%M:%S"
      == some (dt 2026 12 12 9 53 30))
  check "strptime names"
    (DateTime.strptime "12 December 2026" "%d %B %Y" == some (dt 2026 12 12 0 0 0))
  check "strptime PM"
    (DateTime.strptime "03:04 PM" "%I:%M %p" == some (dt 1900 1 1 15 4 0))
  check "strptime doy"
    (DateTime.strptime "2024-366" "%Y-%j" == some (dt 2024 12 31 0 0 0))
  check "strptime invalid rejected"
    (DateTime.strptime "2026-02-30" "%Y-%m-%d").isNone
  check "strftime/strptime roundtrip"
    (let x := dt 2026 12 12 9 53 30 123456
     DateTime.strptime (x.strftime "%Y-%m-%d %H:%M:%S.%f") "%Y-%m-%d %H:%M:%S.%f"
       == some x)

  -- nowUtc（外部 date 指令；只驗證合理範圍與格式）
  let now ← nowUtc
  check "nowUtc year sane" (2020 ≤ now.date.year && now.date.year ≤ 2100)
  check "nowUtc valid" now.date.isValid

  let checks ← checksRef.get
  let failed := checks.filter fun c => !c.2
  for c in checks do
    IO.println s!"{if c.2 then "PASS" else "FAIL"} {c.1}"
  IO.println s!"{checks.size - failed.size}/{checks.size} checks passed"
  return if failed.isEmpty then 0 else 1
