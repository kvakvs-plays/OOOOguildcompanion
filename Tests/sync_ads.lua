-- Host test of Addon/Src/Ads/AdData.lua and Addon/Src/Ads/Ads.lua: schema validation, officer CRUD,
-- non-officer write refusals, officer-authoritative sync over fakenet, active/postable queries,
-- layout helpers, account-wide personal ads, and post timer isolation.
local T = dofile("Tests/harness.lua")
local Fakenet = dofile("Tests/fakenet.lua")
local Replica = dofile("Tests/fixtures/replica.lua")(T)

local random = T.newRandom()
local OFFICER_RANK, MEMBER_RANK = 0, 5

---Builds a replica with AdData and Ads loaded.
---@param net Fakenet
---@param name string
---@param rankIndex integer?
---@return TestReplica replica
---@return OOOOAdsModel model
local function makeReplica(net, name, rankIndex)
  local r = Replica.new(net, name, { random = random, rankIndex = rankIndex })
  T.load("Addon/Src/Ads/AdData.lua", r.ns)
  T.load("Addon/Src/Ads/Ads.lua", r.ns)
  r.ns.guildState.state = "in"
  local model = r.ns.ads.new({
    sync = r.sync,
    now = function()
      return math.floor(net:Now())
    end,
  })
  return r, model
end

-- 1. AdData validation & cleanText
do
  local net = Fakenet.new({ random = random })
  local officer = makeReplica(net, "Officer One", OFFICER_RANK)
  local adData = officer.ns.adData
  local validId = officer.ns.versionId.make(1700000000, "AAAA", 0)

  T.eq(adData.TABLE, "ads", "TABLE constant")
  T.eq(adData.TRADE_TABLE, "ads_trade", "TRADE_TABLE constant")
  T.eq(adData.MAX_TEXT, 255, "MAX_TEXT constant")
  T.eq(adData.CHANNELS, { "partyRaid", "general", "trade" }, "CHANNELS fixed order")

  -- cleanText
  T.eq(adData.cleanText("  <OO OO> recruiting!  "), "<OO OO> recruiting!", "trims whitespace")
  T.eq({ adData.cleanText("") }, { nil, "empty" }, "rejects empty string")
  T.eq({ adData.cleanText("   \t ") }, { nil, "empty" }, "rejects whitespace-only string")
  T.eq({ adData.cleanText(nil) }, { nil, "empty" }, "rejects nil")
  T.eq({ adData.cleanText(string.rep("a", 255)) }, { string.rep("a", 255) }, "accepts 255 bytes")
  T.eq({ adData.cleanText(string.rep("a", 256)) }, { nil, "too long" }, "rejects 256 bytes")
  T.eq({ adData.cleanText("line1\nline2") }, { nil, "bad character" }, "rejects control characters")
  T.eq({ adData.cleanText("pipe | allowed") }, { "pipe | allowed" }, "allows pipe characters in text")

  -- validate
  local goodPayload = { t = "<OO OO> raid", pr = true, g = false, tr = true, a = true }
  T.eq(adData.validate(validId, goodPayload), true, "accepts valid ad record")
  T.eq(adData.validate("bad-id", goodPayload), false, "rejects malformed id")
  T.eq(adData.validate(validId, "not a table"), false, "rejects non-table payload")
  T.eq(adData.validate(validId, { t = "", pr = false, g = false, tr = false, a = true }), false,
    "rejects empty text in payload")
  T.eq(adData.validate(validId, { t = " leading", pr = false, g = false, tr = false, a = true }), false,
    "rejects untrimmed text in payload")
  T.eq(adData.validate(validId, { t = "ok", pr = 1, g = false, tr = false, a = true }), false,
    "rejects non-boolean pr")
  T.eq(adData.validate(validId, { t = "ok", pr = false, g = nil, tr = false, a = true }), false,
    "rejects missing g")
  T.eq(adData.validate(validId, { t = "ok", pr = false, g = false, tr = false, a = true, extra = 1 }), false,
    "rejects unknown extra field")

  -- validateTrade
  T.eq(adData.validateTrade(validId, { t = 1700000000 }), true, "accepts valid trade timestamp")
  T.eq(adData.validateTrade("bad-id", { t = 1700000000 }), false, "rejects malformed trade id")
  T.eq(adData.validateTrade(validId, { t = 0 }), false, "rejects zero timestamp")
  T.eq(adData.validateTrade(validId, { t = -5 }), false, "rejects negative timestamp")
  T.eq(adData.validateTrade(validId, { t = 123.5 }), false, "rejects non-integer timestamp")
  T.eq(adData.validateTrade(validId, { t = math.huge }), false, "rejects infinite timestamp")
  T.eq(adData.validateTrade(validId, { t = 100, extra = true }), false, "rejects extra trade field")
end

-- 2. Officer CRUD & non-officer write refusals (US1)
do
  local net = Fakenet.new({ random = random })
  local _, officerAds = makeReplica(net, "Officer One", OFFICER_RANK)
  local _, memberAds = makeReplica(net, "Member One", MEMBER_RANK)

  T.eq(officerAds:Count(true), 0, "starts empty")

  -- Non-officer cannot create
  T.eq({ memberAds:Create({ text = "Member ad", general = true, active = true }) }, { nil, "not an officer" },
    "non-officer Create refused")

  -- Officer creates 2 messages (including 0-channel message)
  local id1, err1 = officerAds:Create({
    text = "  <OO OO> Recruiting healers!  ",
    general = true,
    trade = true,
    active = true,
  })
  T.ok(id1 and not err1, "officer creates message 1")
  local id2, err2 = officerAds:Create({
    text = "Draft raid ad",
    partyRaid = false,
    general = false,
    trade = false,
    active = false,
  })
  T.ok(id2 and not err2, "officer creates hidden 0-channel message 2")
  T.ok(id1 < id2, "ids order ascending by creation")

  T.eq(officerAds:Count(true), 2, "count including hidden is 2")
  T.eq(officerAds:Count(false), 1, "count active only is 1")

  local msg1 = officerAds:Get(id1)
  T.eq(msg1, {
    id = id1,
    text = "<OO OO> Recruiting healers!",
    partyRaid = false,
    general = true,
    trade = true,
    active = true,
  }, "message 1 stored normalized")

  -- Update message 1
  T.eq(officerAds:Update(id1, {
    text = "<OO OO> Recruiting tanks & healers!",
    partyRaid = true,
    general = true,
    trade = false,
    active = true,
  }), true, "officer updates message 1")
  T.eq(officerAds:Get(id1).text, "<OO OO> Recruiting tanks & healers!", "updated text persisted")
  T.eq(officerAds:Get(id1).partyRaid, true, "updated partyRaid flag")
  T.eq(officerAds:Get(id1).trade, false, "updated trade flag")

  T.eq(officerAds:Update(id1, { text = "Updated active ad", general = true }), true, "omit active on update")
  T.eq(officerAds:Get(id1).active, true, "omitting active keeps an active ad visible")
  T.eq(officerAds:Update(id2, { text = "Updated draft" }), true, "omit active on draft update")
  T.eq(officerAds:Get(id2).active, false, "omitting active keeps a hidden ad hidden")

  -- SetActive
  T.eq(officerAds:SetActive(id2, true), true, "officer activates message 2")
  T.eq(officerAds:Get(id2).active, true, "message 2 is now active")
  T.eq(officerAds:SetActive(id2, false), true, "officer hides message 2 again")
  T.eq(officerAds:Get(id2).active, false, "message 2 is hidden again")

  -- Validation refusals on Create / Update
  T.eq({ officerAds:Create({ text = "   " }) }, { nil, "empty" }, "empty Create refused")
  T.eq({ officerAds:Update(id1, { text = string.rep("x", 256) }) }, { nil, "too long" }, "too long Update refused")
  T.eq({ officerAds:Update("!!!!!!!!!!!", { text = "nope" }) }, { nil, "no message" }, "missing id Update refused")
  T.eq({ officerAds:SetActive("!!!!!!!!!!!", true) }, { nil, "no message" }, "missing id SetActive refused")
  T.eq({ officerAds:Delete("!!!!!!!!!!!") }, { nil, "no message" }, "missing id Delete refused")

  -- Non-officer cannot Update, SetActive, or Delete
  T.eq({ memberAds:Update(id1, { text = "hack" }) }, { nil, "not an officer" }, "non-officer Update refused")
  T.eq({ memberAds:SetActive(id1, false) }, { nil, "not an officer" }, "non-officer SetActive refused")
  T.eq({ memberAds:Delete(id1) }, { nil, "not an officer" }, "non-officer Delete refused")

  -- Delete both messages including the last remaining message
  T.eq(officerAds:Delete(id1), true, "officer deletes message 1")
  T.eq(officerAds:Get(id1), nil, "message 1 removed")
  T.eq(officerAds:Delete(id2), true, "officer deletes last remaining message 2")
  T.eq(officerAds:Count(true), 0, "list is validly empty after deleting last message")
  local id3 = officerAds:Create({ text = "Fresh message after empty", trade = true })
  T.ok(id3, "officer can create again after deleting all messages")
end

-- 3. Officer-authoritative synchronization over fakenet (US2)
do
  local codec = Replica.codec
  local TABLE = "ads"

  local function joinRaw(net, name, rankIndex)
    local member = { endpoint = net:Join(name, rankIndex), got = {} }
    member.endpoint.receive = function(text, distribution, sender)
      local messageType, fields = codec.decode(text)
      if distribution == "WHISPER" then
        member.got[#member.got + 1] = { type = messageType, fields = fields, sender = sender }
      end
    end
    function member:Send(messageType, target, ...)
      self.endpoint:Send(codec.encode(messageType, ...), Replica.protocol.CHANNELS[messageType], target)
    end
    function member:Of(messageType)
      local list = {}
      for _, message in ipairs(self.got) do
        if message.type == messageType then
          list[#list + 1] = message.fields
        end
      end
      return list
    end
    return member
  end

  -- Live officer -> member push, offline catch-up from officer, concurrent officer edits, tombstone delete
  local net = Fakenet.new({ random = random })
  local officerA, adsA = makeReplica(net, "Officer Alpha", OFFICER_RANK)
  local officerB, adsB = makeReplica(net, "Officer Beta", OFFICER_RANK)
  local memberOnline, adsOnline = makeReplica(net, "Member Online", MEMBER_RANK)
  officerA:Login()
  officerB:Login()
  memberOnline:Login()
  net:Advance(100)

  local id1 = adsA:Create({ text = "<OO OO> Raid spots open!", general = true, trade = true, active = true })
  net:Advance(100)
  T.eq(adsOnline:Get(id1).text, "<OO OO> Raid spots open!", "online member receives officer ad via live push")
  T.eq(adsB:Get(id1).text, "<OO OO> Raid spots open!", "second officer receives ad")

  -- The Ads tab saves the whole draft through Update, even when only Active changed.
  local draft = adsA:Get(id1)
  draft.active = false
  T.eq(adsA:Update(id1, draft), true, "officer saves an unchecked Active box")
  T.eq(adsA:Get(id1), draft, "saving hides the ad without changing its text or channels")
  net:Advance(100)
  T.eq(adsB:Get(id1).active, false, "second officer sees the hidden ad")
  T.eq(adsOnline:Get(id1).active, false, "member receives the hidden state")
  T.eq(adsOnline:Postable(), {}, "hidden ad disappears from the member's posting panel")

  draft.active = true
  T.eq(adsA:Update(id1, draft), true, "officer reactivates the ad through Save")
  net:Advance(100)
  T.eq(adsOnline:Postable(), { draft }, "reactivated ad returns to the member's posting panel")

  -- Concurrent edits by two officers: different messages + same message sequential overwrite
  local id2 = adsB:Create({ text = "<OO OO> Dungeons!", partyRaid = true, active = true })
  adsA:Update(id1, { text = "<OO OO> Raid spots (updated A)", general = true, trade = true, active = true })
  net:Advance(5)
  adsB:Update(id1, { text = "<OO OO> Raid spots (updated B)", general = true, trade = true, active = true })
  net:Advance(200)
  T.eq(adsA:Get(id1).text, "<OO OO> Raid spots (updated B)", "officer A converges to latest edit")
  T.eq(adsOnline:Get(id1).text, "<OO OO> Raid spots (updated B)", "online member converges to latest edit")
  T.eq(adsOnline:Get(id2).text, "<OO OO> Dungeons!", "online member receives second officer's message")
  T.eq(memberOnline:Version(TABLE), officerA:Version(TABLE), "member and officer A versions match")
  T.eq(officerB:Version(TABLE), officerA:Version(TABLE), "officer B and officer A versions match")

  -- Offline member logs in while an officer is online and catches up
  local memberLate, adsLate = makeReplica(net, "Member Late", MEMBER_RANK)
  memberLate:Login()
  net:Advance(200)
  T.eq(adsLate:Count(true), 2, "offline member catches up from online officer")
  T.eq(adsLate:Get(id1).text, "<OO OO> Raid spots (updated B)", "offline member has latest ad 1")
  T.eq(adsLate:Get(id2).text, "<OO OO> Dungeons!", "offline member has ad 2")

  -- Tombstone deletion propagation
  T.eq(adsA:Delete(id2), true, "officer deletes ad 2")
  net:Advance(200)
  T.eq(adsOnline:Get(id2), nil, "tombstone deletion propagates to online member")
  T.eq(adsLate:Get(id2), nil, "tombstone deletion propagates to late member")
  T.eq(adsB:Get(id2), nil, "tombstone deletion propagates to second officer")

  -- Forged non-officer push & pull refusal
  local rawMember = joinRaw(net, "Raw Member", MEMBER_RANK)
  local versionId = memberOnline.ns.versionId
  local now = math.floor(net:Now())
  local forgedId = versionId.make(now + 10, "XXXX", 0)
  local forgedVersion = versionId.make(now + 10, "XXXX", 0) .. "!!!!!"
  local beforeVersion = memberOnline:Version(TABLE)
  rawMember:Send("P", nil, TABLE, 1, forgedVersion, forgedVersion, true, { XXXX = versionId.ZERO },
    Replica.protocol.packRecords({ {
      key = forgedId,
      id = forgedId,
      payload = { t = "Forged ad", pr = true, g = true, tr = true, a = true },
    } }))
  net:Advance(10)
  T.eq(adsOnline:Get(forgedId), nil, "forged push from non-officer is rejected")
  T.eq(memberOnline:Version(TABLE), beforeVersion, "member table version unchanged after forged push")

  -- Member refuses pull requests for `ads`, officer serves them
  rawMember:Send("Q", "Member Online", TABLE, 1, 11, "")
  rawMember:Send("Q", "Officer Alpha", TABLE, 1, 12, "")
  net:Advance(5)
  T.eq(rawMember:Of("B"), { { table = TABLE, nonce = 11, reason = "source", retry = 3600 } },
    "non-officer refuses pull request for ads with reason source")
  T.ok(#rawMember:Of("D") >= 1, "officer answers pull request for ads")

  -- No pull when only non-officer peers are online
  officerA:Logout()
  officerB:Logout()
  net:Advance(10)
  local since = net:Now()
  local memberAlone, adsAlone = makeReplica(net, "Member Alone", MEMBER_RANK)
  memberAlone:Login()
  net:Advance(600)
  T.eq(Replica.count(net, "Q", "Member Alone", since), 0, "member does not pull ads from non-officer peers")
  T.eq(adsAlone:Count(true), 0, "member waits for an officer to come online")
end

-- 4. Active vs. hidden visibility and channel filtering queries (US3)
do
  local net = Fakenet.new({ random = random })
  local _, ads = makeReplica(net, "Officer One", OFFICER_RANK)

  local idGenTrade = ads:Create({ text = "General + Trade", general = true, trade = true, active = true })
  local idParty = ads:Create({ text = "Party only", partyRaid = true, active = true })
  local idNoChan = ads:Create({ text = "Active no channels", active = true })
  local idHidden = ads:Create({ text = "Hidden all channels", partyRaid = true, general = true, trade = true,
    active = false })

  local function ids(list)
    local out = {}
    for i, item in ipairs(list) do
      out[i] = item.id
    end
    return out
  end

  T.eq(ids(ads:List(true)), { idGenTrade, idParty, idNoChan, idHidden }, "List(true) returns all in id order")
  T.eq(ids(ads:List(false)), { idGenTrade, idParty, idNoChan }, "List(false) excludes hidden")
  T.eq(ids(ads:Active()), { idGenTrade, idParty, idNoChan }, "Active(nil) returns all active")
  T.eq(ids(ads:Active("partyRaid")), { idParty }, "Active('partyRaid') filters correctly")
  T.eq(ids(ads:Active("general")), { idGenTrade }, "Active('general') filters correctly")
  T.eq(ids(ads:Active("trade")), { idGenTrade }, "Active('trade') filters correctly")
  T.eq(ids(ads:Active("unknown")), {}, "Active('unknown') returns empty")
  T.eq(ids(ads:Postable()), { idGenTrade, idParty }, "Postable() excludes hidden and 0-channel messages")

  -- Hiding and re-activating
  ads:SetActive(idGenTrade, false)
  T.eq(ids(ads:Postable()), { idParty }, "hiding removes from Postable()")
  T.eq(ids(ads:Active("trade")), {}, "hiding removes from Active('trade')")
  T.eq(ids(ads:List(true)), { idGenTrade, idParty, idNoChan, idHidden }, "hidden remains in List(true)")

  ads:SetActive(idGenTrade, true)
  T.eq(ids(ads:Postable()), { idGenTrade, idParty }, "re-activating restores to Postable()")
  T.eq(ads:Get(idGenTrade).general, true, "preserved general flag after re-activate")
  T.eq(ads:Get(idGenTrade).trade, true, "preserved trade flag after re-activate")
end

-- 5. AdsPanelLayout pure geometry, drag-bar placement, edge snapping & elapsed formatting (US4)
do
  local layoutNs = T.load("Addon/Src/Ads/AdsPanelLayout.lua")
  local layout = layoutNs.adsPanelLayout

  -- formatElapsed
  T.eq(layout.formatElapsed(nil), "post", "nil elapsed -> post")
  T.eq(layout.formatElapsed(-10), "post", "negative elapsed -> post")
  T.eq(layout.formatElapsed(0), "0s", "0 seconds -> 0s")
  T.eq(layout.formatElapsed(59.9), "59s", "59.9 seconds -> 59s")
  T.eq(layout.formatElapsed(60), "1m", "60 seconds -> 1m")
  T.eq(layout.formatElapsed(3599), "59m", "3599 seconds -> 59m")
  T.eq(layout.formatElapsed(3600), "1h", "3600 seconds -> 1h")
  T.eq(layout.formatElapsed(86399), "23h", "86399 seconds -> 23h")
  T.eq(layout.formatElapsed(86400), "1d", "86400 seconds -> 1d")

  -- dragBarSide: smaller side gets the drag bar
  T.eq(layout.dragBarSide(80, 120), "TOP", "narrower than tall -> TOP drag bar")
  T.eq(layout.dragBarSide(100, 100), "TOP", "square -> TOP drag bar")
  T.eq(layout.dragBarSide(160, 40), "LEFT", "shorter than wide -> LEFT drag bar")

  -- snapToEdge: left, right, top, bottom, and free-floating
  local leftSnap = layout.snapToEdge({ left = 10, right = 110, top = 540, bottom = 500 }, 1920, 1080, 24)
  T.eq(leftSnap, { edge = "LEFT", x = 0, y = 500 }, "snaps flush to LEFT edge")

  local rightSnap = layout.snapToEdge({ left = 1805, right = 1905, top = 540, bottom = 500 }, 1920, 1080, 24)
  T.eq(rightSnap, { edge = "RIGHT", x = 1820, y = 500 }, "snaps flush to RIGHT edge")

  local bottomSnap = layout.snapToEdge({ left = 400, right = 500, top = 55, bottom = 15 }, 1920, 1080, 24)
  T.eq(bottomSnap, { edge = "BOTTOM", x = 400, y = 0 }, "snaps flush to BOTTOM edge")

  local topSnap = layout.snapToEdge({ left = 400, right = 500, top = 1068, bottom = 1028 }, 1920, 1080, 24)
  T.eq(topSnap, { edge = "TOP", x = 400, y = 1040 }, "snaps flush to TOP edge")

  local floating = layout.snapToEdge({ left = 300, right = 400, top = 540, bottom = 500 }, 1920, 1080, 24)
  T.eq(floating, { edge = nil, x = 300, y = 500 }, "stays floating when away from all edges")

  -- clampPosition preserves flush contact on edge after resize
  local cx, cy = layout.clampPosition(1820, 900, 100, 40, 1280, 720, "RIGHT")
  T.eq({ cx, cy }, { 1180, 680 }, "clampPosition keeps RIGHT edge flush and clamps y on smaller screen")
  local lx, ly = layout.clampPosition(50, -20, 100, 40, 1280, 720, "LEFT")
  T.eq({ lx, ly }, { 0, 0 }, "clampPosition keeps LEFT edge flush and clamps negative y")
end

-- 6. Dual-scope post timers: local Party/Raid & General vs. guild-synced per-message Trade (US4)
do
  local net = Fakenet.new({ random = random })
  local officer, officerAds = makeReplica(net, "Officer One", OFFICER_RANK)
  local member, memberAds = makeReplica(net, "Member One", MEMBER_RANK)
  officer:Login()
  member:Login()
  net:Advance(100)

  local id1 = officerAds:Create({ text = "Ad 1", partyRaid = true, general = true, trade = true, active = true })
  local id2 = officerAds:Create({ text = "Ad 2", general = true, trade = true, active = true })
  net:Advance(100)
  T.ok(memberAds:Get(id1) and memberAds:Get(id2), "member received both ads")

  -- Never posted yet
  T.eq(officerAds:LastPosted(id1, "general"), nil, "never posted general -> nil")
  T.eq(officerAds:LastPosted(id1, "trade"), nil, "never posted trade -> nil")

  -- Refusals for invalid message or unconfigured channel
  T.eq({ memberAds:RecordPost("!!!!!!!!!!!", "general") }, { nil, "no message" }, "RecordPost missing id refused")
  T.eq({ memberAds:RecordPost(id2, "partyRaid") }, { nil, "bad channel" }, "RecordPost unconfigured channel refused")

  -- Local timers (general & partyRaid) stay isolated per player
  local tGen = math.floor(net:Now())
  T.eq(officerAds:RecordPost(id1, "general", tGen), true, "officer records local general post")
  T.eq(officerAds:RecordPost(id1, "partyRaid", tGen + 1), true, "officer records local partyRaid post")
  net:Advance(60)
  T.eq(officerAds:LastPosted(id1, "general"), tGen, "officer sees own general timestamp")
  T.eq(officerAds:LastPosted(id1, "partyRaid"), tGen + 1, "officer sees own partyRaid timestamp")
  T.eq(memberAds:LastPosted(id1, "general"), nil, "member does NOT receive officer's local general timestamp")
  T.eq(memberAds:LastPosted(id1, "partyRaid"), nil, "member does NOT receive officer's local partyRaid timestamp")

  -- Trade timer is guild-synced per message (any guild member can write ads_trade)
  local tTrade1 = math.floor(net:Now())
  T.eq(memberAds:RecordPost(id1, "trade", tTrade1), true, "regular member records Trade post for ad 1")
  net:Advance(60)
  T.eq(memberAds:LastPosted(id1, "trade"), tTrade1, "member sees own Trade timestamp for ad 1")
  T.eq(officerAds:LastPosted(id1, "trade"), tTrade1, "officer receives synced Trade timestamp for ad 1")
  T.eq(officerAds:LastPosted(id2, "trade"), nil, "ad 2 Trade timer remains independent (nil)")

  -- Officer posts ad 2 to Trade -> syncs to member without touching ad 1
  local tTrade2 = math.floor(net:Now())
  T.eq(officerAds:RecordPost(id2, "trade", tTrade2), true, "officer records Trade post for ad 2")
  net:Advance(60)
  T.eq(memberAds:LastPosted(id2, "trade"), tTrade2, "member receives synced Trade timestamp for ad 2")
  T.eq(memberAds:LastPosted(id1, "trade"), tTrade1, "ad 1 Trade timestamp untouched")

  -- PruneLocalTimers removes entries for deleted messages
  officerAds:Delete(id1)
  officerAds:PruneLocalTimers()
  T.eq(officerAds:LastPosted(id1, "general"), nil, "PruneLocalTimers clears deleted message local timer")
end

-- 7. Blink selection and color interpolation (AdsPanelLayout.lua)
do
  local ns = {}
  T.load("Addon/Src/Ads/AdsPanelLayout.lua", ns)
  local layout = ns.adsPanelLayout

  local function approx(actual, expected, msg)
    T.ok(math.abs(actual - expected) < 1e-6, msg .. " (got " .. tostring(actual) .. ", expected " .. expected .. ")")
  end

  -- blinkFactor: 0 -> 1 over 0.2s, 1 -> 0 over 0.8s, repeating every 1.0s
  approx(layout.blinkFactor(0), 0, "blinkFactor at 0s is 0")
  approx(layout.blinkFactor(0.1), 0.5, "blinkFactor at 0.1s is 0.5")
  approx(layout.blinkFactor(0.2), 1.0, "blinkFactor at 0.2s peaks at 1.0")
  approx(layout.blinkFactor(0.6), 0.5, "blinkFactor at 0.6s is halfway back (0.5)")
  approx(layout.blinkFactor(1.0), 0, "blinkFactor wraps at 1.0s")
  approx(layout.blinkFactor(2.2), 1.0, "blinkFactor repeats across cycles")
  approx(layout.blinkFactor(-1), 0, "blinkFactor clamps negative time to 0")

  -- blendToWhite
  local r0, g0, b0 = layout.blendToWhite(0.2, 0.4, 0.8, 0)
  approx(r0, 0.2, "blendToWhite 0 preserves r")
  approx(g0, 0.4, "blendToWhite 0 preserves g")
  approx(b0, 0.8, "blendToWhite 0 preserves b")
  local r1, g1, b1 = layout.blendToWhite(0.2, 0.4, 0.8, 1)
  approx(r1, 1.0, "blendToWhite 1 reaches white r")
  approx(g1, 1.0, "blendToWhite 1 reaches white g")
  approx(b1, 1.0, "blendToWhite 1 reaches white b")
  local rh, gh, bh = layout.blendToWhite(0.2, 0.6, 0.4, 0.5)
  approx(rh, 0.6, "blendToWhite 0.5 midpoints r")
  approx(gh, 0.8, "blendToWhite 0.5 midpoints g")
  approx(bh, 0.7, "blendToWhite 0.5 midpoints b")

  -- selectBlinkTarget: combat suppresses blinking
  local pr = { id = "1", channel = "partyRaid", enabled = true, elapsed = 5000 }
  local genOld = { id = "1", channel = "general", enabled = true, elapsed = 3000 }
  local tradeOver = { id = "1", channel = "trade", enabled = true, elapsed = 1201 }
  T.eq(layout.selectBlinkTarget({ pr, genOld, tradeOver }, true), nil, "never blinks in combat")

  -- Prefers trade over general even if general is older
  T.eq(layout.selectBlinkTarget({ pr, genOld, tradeOver }, false), tradeOver,
    "prefers available overdue trade over general")

  -- Falls back to general when trade is unavailable or <= 20 min
  local tradeDisabled = { id = "1", channel = "trade", enabled = false, elapsed = 5000 }
  local tradeFresh = { id = "2", channel = "trade", enabled = true, elapsed = 1200 }
  T.eq(layout.selectBlinkTarget({ pr, genOld, tradeDisabled, tradeFresh }, false), genOld,
    "falls back to general when trade is unavailable or not over 20m")

  -- Never blinks partyRaid alone
  T.eq(layout.selectBlinkTarget({ pr }, false), nil, "partyRaid never blinks")

  -- Never-posted (nil elapsed) qualifies and beats numeric elapsed within same channel
  local tradeNever = { id = "2", channel = "trade", enabled = true, elapsed = nil }
  T.eq(layout.selectBlinkTarget({ tradeOver, tradeNever }, false), tradeNever,
    "never-posted trade qualifies and is preferred over numeric elapsed")

  -- Among multiple overdue entries of same channel, picks the most overdue (single blinking button)
  local genOlder = { id = "2", channel = "general", enabled = true, elapsed = 4000 }
  T.eq(layout.selectBlinkTarget({ genOld, genOlder }, false), genOlder,
    "picks the most overdue general button")
end

-- 8. Personal ads and all their timers stay on the account, even for an officer posting to Trade.
do
  local net = Fakenet.new({ random = random })
  local officer, guild = makeReplica(net, "Guild Officer", OFFICER_RANK)
  local member, ads = makeReplica(net, "Guild Member", MEMBER_RANK)
  officer:Login()
  member:Login()
  net:Advance(100)
  local shared = guild:Create({ text = "Guild recruiting", general = true })
  net:Advance(100)
  local guildAd = ads:Get(shared)
  local adVersion, tradeVersion = member:Version("ads"), member:Version("ads_trade")
  local refreshes = 0
  ads.onPersonalChanged = function()
    refreshes = refreshes + 1
  end

  member.ns.guildState.state = "outside"
  T.eq({ ads:CreatePersonal({ text = "No guild" }) }, { nil, "not in guild" }, "requires guild membership")
  member.ns.guildState.state = "in"
  T.eq({ ads:CreatePersonal({ text = "  " }) }, { nil, "empty" }, "personal ad validates text")
  local id = ads:CreatePersonal({ text = "  My crafts  ", partyRaid = true, general = true, trade = true })
  T.ok(id and not member.ns.adData.isId(id), "member creates an id outside the guild key space")
  local mine = ads:Get(id)
  T.eq(mine.personal, true, "personal scope is explicit")
  T.eq(mine.text, "My crafts", "personal text is trimmed")
  T.eq(ads:List(true, true), { mine }, "member editor can list only personal ads")
  T.eq(ads:Postable(), { guildAd, mine }, "panel includes guild and personal ads")
  T.eq(ads:Active("trade"), { mine }, "personal channel filtering")
  T.eq({ ads:Update(shared, mine) }, { nil, "not an officer" }, "draft cannot grant guild editing permission")
  T.eq({ ads:Update(id, { text = string.rep("x", 256) }) }, { nil, "too long" }, "rejects long personal edit")
  T.eq(refreshes, 1, "only successful creation refreshes the panel")

  local now = math.floor(net:Now())
  for _, channel in ipairs(member.ns.adData.CHANNELS) do
    T.eq(ads:RecordPost(id, channel, now), true, "personal post to " .. channel)
  end
  ads:PruneLocalTimers()
  local alt = member.ns.ads.new({ sync = member.sync, localStore = ads.localStore })
  T.eq(alt:Get(id), mine, "another character on the same account has the personal ad")
  for _, channel in ipairs(member.ns.adData.CHANNELS) do
    T.eq(alt:LastPosted(id, channel), now, "account keeps the personal timer for " .. channel)
  end
  T.eq(ads:Update(id, { text = "My edited ad", active = false, trade = true }), true, "member hides personal ad")
  T.eq(alt:Get(id).text, "My edited ad", "personal edits persist")
  T.eq(ads:Postable(), { guildAd }, "hidden personal ad leaves guild ad visible")
  T.eq(ads:SetActive(id, true), true, "member reactivates personal ad")
  T.eq(ads:Get(id).personal, true, "visibility changes keep the ad personal")
  net:Advance(100)
  T.eq(guild:Get(id), nil, "officer did not receive member's personal ad")
  T.eq(guild:LastPosted(id, "trade"), nil, "officer did not receive member's Trade timestamp")

  local ownId = guild:CreatePersonal({ text = "Officer private", trade = true })
  T.eq(guild:RecordPost(ownId, "trade", now + 1), true, "officer also posts personal ads locally")
  net:Advance(100)
  T.eq(ads:Get(id).text, "My edited ad", "each account keeps its own text")
  T.eq(ads:LastPosted(id, "trade"), now, "each account keeps its own timer")
  T.eq(ads:Count(true), 2, "officer's personal ad never reaches member")
  T.eq(ads:Delete(id), true, "member deletes personal ad")
  T.eq(alt:Get(id), nil, "personal delete persists")
  T.eq(alt.localStore.posted[id], nil, "personal delete removes all its timers")
  T.eq(guild:Get(ownId).text, "Officer private", "delete leaves the other account alone")
  T.eq(refreshes, 4, "create, update, reactivation and deletion refresh the panel")
  for _, replica in ipairs({ member, officer }) do
    T.eq(replica:Version("ads"), adVersion, "personal changes never modify synchronized ads")
    T.eq(replica:Version("ads_trade"), tradeVersion, "personal posts never modify synchronized Trade timers")
  end
end

T.finish()
