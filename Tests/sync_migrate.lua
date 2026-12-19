-- Host test of Addon/Src/Database.lua: migration of the saved variables and the origin of the install.
local T = dofile("Tests/harness.lua")

local ns = T.load("Addon/Src/Sync/Base94.lua")
T.load("Addon/Src/Sync/VersionId.lua", ns)
T.load("Addon/Src/Database.lua", ns)
local database = ns.database
local random = T.newRandom()

---Copies a value with all tables inside it.
local function copy(value)
  if type(value) ~= "table" then
    return value
  end
  local result = {}
  for key, item in pairs(value) do
    result[key] = copy(item)
  end
  return result
end

T.eq(database.SCHEMA_VERSION, 6, "the layout version is 6")

-- A version 1 database with emoji settings
do
  local db = {
    profile = { emoji = { disabled = { kekw = true } } },
    global = { schemaVersion = 1, probeResults = { strings = { build = "70300", lines = { "x" } } } },
  }
  local before = copy(db)
  T.eq(database.migrate(db, random), true, "a version 1 database is usable")
  T.eq(db.profile, before.profile, "the emoji settings are unchanged")
  T.eq(db.global.probeResults, before.global.probeResults, "other global data is unchanged")
  T.eq(db.global.schemaVersion, 6, "the layout version is raised to 6")
  T.eq(db.global.gamble, { noticed = {} }, "the gambling state exists and is empty")
  T.eq(db.global.ads, { posted = {}, personal = {}, nextPersonalId = 1 }, "the ads state exists and is empty")
  T.eq(db.global.sync.tables, {}, "the sync structure exists and has no tables")
  T.eq(db.global.mentions, { lines = {} }, "the mention list exists and is empty")
  local origin = db.global.sync.origin
  T.ok(type(origin) == "string" and #origin == 4 and ns.base94.isValid(origin), "the origin is 4 base-94 characters")

  -- A second run changes nothing
  local afterFirst = copy(db)
  T.eq(database.migrate(db, random), true, "a second run is usable")
  T.eq(db, afterFirst, "a second run changes nothing")
  T.eq(db.global.sync.origin, origin, "the origin stays the same")
end

-- A database without a version: the first run of the addon, or data from before the version field
do
  local db = { profile = {}, global = {} }
  T.eq(database.migrate(db, random), true, "a database without a version is usable")
  T.eq(db.global.schemaVersion, 6, "it gets the current layout version")
  T.ok(db.global.sync.origin, "it gets an origin")
end

-- Existing sync data is kept
do
  local tables = { debug = { schema = 1, clock = {}, maxId = "!!!!!!!!!!!", fp = 0, records = {} } }
  local db = { profile = {}, global = { schemaVersion = 2, sync = { origin = "aB3$", tables = tables } } }
  local before = copy(db)
  T.eq(database.migrate(db, random), true, "a version 2 database is usable")
  T.eq(db.global.sync, before.global.sync, "the sync data of a version 2 database is unchanged")
  T.ok(db.global.sync.tables == tables, "the stored tables are the same object")
  T.eq({ db.global.schemaVersion, db.global.mentions }, { 6, { lines = {} } }, "it gets the mention list of version 3")

  -- A version 6 database keeps its mention list
  local lines = { ["some id"] = true }
  db.global.mentions = { lines = lines, lastOnline = 1700000000 }
  before = copy(db)
  T.eq(database.migrate(db, random), true, "a version 6 database is usable")
  T.eq(db, before, "a version 6 database is unchanged")
  T.ok(db.global.mentions.lines == lines, "the stored mention list is the same object")
end

-- A version 3 database gets the gambling state; what is there stays
do
  local db = { profile = {}, global = { schemaVersion = 3, sync = { origin = "aB3$", tables = {} },
    mentions = { lines = { x = true } } } }
  local before = copy(db)
  T.eq(database.migrate(db, random), true, "a version 3 database is usable")
  T.eq(db.global.gamble, { noticed = {} }, "it gets the gambling state")
  T.eq(db.global.ads, { posted = {}, personal = {}, nextPersonalId = 1 }, "it gets the ads state")
  db.global.gamble = nil
  db.global.ads = nil
  before.global.schemaVersion = 6
  T.eq(db, before, "nothing else changed except the version")
end

-- A version 4 database gets the ads state; existing ads state is kept
do
  local posted = { ["some id"] = { general = 1700000000 } }
  local db = { profile = {}, global = { schemaVersion = 4, sync = { origin = "aB3$", tables = {} },
    ads = { posted = posted, other = 1 } } }
  database.migrate(db, random)
  T.eq(db.global.schemaVersion, 6, "a version 4 database is raised to 6")
  T.ok(db.global.ads.posted == posted and db.global.ads.other == 1, "an existing ads state is kept")
  db = { profile = {}, global = { schemaVersion = 4, sync = { origin = "aB3$", tables = {} }, ads = { other = 1 } } }
  database.migrate(db, random)
  T.eq(db.global.ads, { other = 1, posted = {}, personal = {}, nextPersonalId = 1 }, "a missing posted map is added")
end

-- A version 5 database adds personal ads without replacing its post timers or other data.
do
  local posted = { ["some id"] = { general = 1700000000, trade = 1700000020 } }
  local db = { profile = {}, global = { schemaVersion = 5, sync = { origin = "aB3$", tables = {} },
    ads = { posted = posted, other = 1 } } }
  T.eq(database.migrate(db, random), true, "a version 5 database is usable")
  T.eq(db.global.schemaVersion, 6, "a version 5 database is raised to 6")
  T.eq(db.global.ads, { posted = posted, other = 1, personal = {}, nextPersonalId = 1 },
    "personal ads start empty with the first id available")
  T.ok(db.global.ads.posted == posted, "the existing post timers stay the same object")

  local personal = { ["personal-ad:0000000004"] = { t = "Personal ad", pr = true, g = false, tr = false, a = false } }
  db.global.schemaVersion = 5
  db.global.ads.personal = personal
  db.global.ads.nextPersonalId = 5
  T.eq(database.migrate(db, random), true, "existing personal ads can be migrated")
  T.ok(db.global.ads.personal == personal, "existing personal ads stay the same object")
  T.eq(db.global.ads.nextPersonalId, 5, "an existing personal id counter is preserved")
  local before = copy(db)
  T.eq(database.migrate(db, random), true, "the personal ads migration can run again")
  T.eq(db, before, "a second run keeps personal ads and timers unchanged")
end

-- A gambling state that exists is kept; a missing list of notices is added
do
  local noticed = { ["some event"] = true }
  local db = { profile = {}, global = { schemaVersion = 3, sync = { origin = "aB3$", tables = {} },
    gamble = { noticed = noticed, other = 1 } } }
  database.migrate(db, random)
  T.ok(db.global.gamble.noticed == noticed and db.global.gamble.other == 1, "an existing gambling state is kept")
  db = { profile = {}, global = { schemaVersion = 3, sync = { origin = "aB3$", tables = {} }, gamble = { other = 1 } } }
  database.migrate(db, random)
  T.eq(db.global.gamble, { other = 1, noticed = {} }, "a missing list of notices is added")
end

-- An origin that cannot be used is the only case in which one is made for an existing database
for name, bad in pairs({ ["a missing origin"] = false, ["a short origin"] = "abc", ["an origin with a space"] = "a cd",
  ["a number"] = 1234 }) do
  local db = { profile = {}, global = { schemaVersion = 3, sync = { origin = bad or nil, tables = {} } } }
  database.migrate(db, random)
  local origin = db.global.sync.origin
  T.ok(type(origin) == "string" and #origin == 4 and ns.base94.isValid(origin), name .. " is replaced by a new one")
end

-- Two installs get different origins
do
  local first, second = { global = {} }, { global = {} }
  database.migrate(first, random)
  database.migrate(second, random)
  T.ok(first.global.sync.origin ~= second.global.sync.origin, "two installs get different origins")
end

-- A database of a newer addon version is left alone
for name, version in pairs({ ["a greater version"] = 7, ["a version that is not a number"] = "5" }) do
  local db = { profile = { emoji = { disabled = {} } }, global = { schemaVersion = version, future = { 1, 2 } } }
  local before = copy(db)
  T.eq(database.migrate(db, random), false, name .. " is not usable")
  T.eq(db, before, name .. " is left alone")
end

T.finish()
