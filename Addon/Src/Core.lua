local addonName, ns = ...

---@class OOOOEmojiSettings
---@field disabled table<string, boolean> Emoji name -> true when the user turned the emoji off

---@class OOOOGeneralSettings
---@field optAlias boolean True when `/opt` opens the settings window, like `/oooo opt`
---@field emojiSize integer Side of an emoji in chat in pixels: 16, 20, 24, 32, or 40
---@field emojiStandard boolean true when chat shows the standard emoji of Discord that the addon has
---@field emojiChannels table<string, boolean> Key of `ns.emojiChat.CHANNELS` -> true when emoji are shown in
---that kind of chat
---@field teamAliases boolean true when chat shows the alias of the team of a character (Teams/TeamChat.lua)

---@class OOOOSyncSettings
---@field tables table<string, OOOOSyncPolicyOverride> Table name -> what the user changed of its send policy

---@class OOOOMentionSettings
---@field watch string Nicknames and keywords that the user watches, separated by commas, as typed
---@field notifyOnLogin boolean true: a notice after login when an unread mention waits

---@class OOOOAdsPanelPosition
---@field edge "LEFT"|"RIGHT"|"TOP"|"BOTTOM"|nil Screen edge the floating panel is snapped to
---@field x number|nil Left offset in UIParent coordinates
---@field y number|nil Bottom offset in UIParent coordinates

---@class OOOOAdsProfileSettings
---@field panelEnabled boolean|nil nil: rank default (true for officers, false for members); boolean: user override
---@field panel OOOOAdsPanelPosition Persisted floating panel dock and position

---@class OOOOGlobalAdsStore
---@field posted table<string, table<string, integer>> Message id -> local post timestamps by channel
---@field personal table<string, OOOOAdPayload> Account-wide personal advertisement messages
---@field nextPersonalId integer Next unused personal advertisement id

---@class OOOOProfile
---@field general OOOOGeneralSettings
---@field emoji OOOOEmojiSettings
---@field sync OOOOSyncSettings
---@field mentions OOOOMentionSettings
---@field window OOOOMainWindowSettings
---@field changelog OOOOChangelogSettings
---@field ads OOOOAdsProfileSettings

---@class OOOOGlobalSettings
---@field changelogSeen string|nil The addon version whose "What's new" window the user has opened
---@field schemaVersion integer|nil Version of the saved variables layout, for migrations
---@field probeResults table<string, OOOOProbeResult>|nil Probe name -> last result, written by SyncProbe.lua
---@field probeCursor table<string, integer>|nil Next unused id per kind of the probe `nameload` (ProfessionProbe.lua)
---@field professionLoginWatch boolean|nil true when `/oooo sync probe professions login` waits for the next login
---@field sync OOOOSyncData|nil The shared database; created by the migration to layout 2 (Database.lua)
---@field mentions OOOOMentionStore|nil The list of mentions; created by the migration to layout 3
---@field gamble OOOOGambleStore|nil The state of the gambling feature; created by the migration to layout 4
---@field ads OOOOGlobalAdsStore|nil Personal ads and local post timestamps; created by migrations to layouts 5 and 6
---@field debugTable boolean|nil true in the developer mode (`/oooo sync debug on`): the table `debug`, the
---Sync page of the settings, and its send settings; off when absent
---@field defaultKeySet boolean|nil true when the account's key bindings got the default key of the addon window

---@class OOOOCharacterSettings
---@field defaultKeySet boolean|nil The same for a character that has its own key bindings

---@class OOOODatabase AceDB-3.0 database object
---@field profile OOOOProfile
---@field global OOOOGlobalSettings
---@field char OOOOCharacterSettings

---@class OOOONamespace
---@field addon OOOOAddon
---@field db OOOODatabase Set in OnInitialize; nil while the files are loading
---@field guildState OOOOGuildState
---@field emoji OOOOEmojiModule
---@field emojiChat OOOOEmojiChat
---@field emojiAtlas OOOOEmojiAtlas
---@field emojiSprites OOOOEmojiSprite[]
---@field emojiTriggerStrings table<string, integer>
---@field emojiAliases table<string, string[]>
---@field emojiOptions table<string, OOOOEmojiOptions>
---@field optionsWindow OOOOOptionsWindow
---@field print fun(text: string) Prints one line for the user
---@field newDispatcher fun(prefix: string): OOOODispatcher
---@field slash OOOODispatcher Commands after `/oooo`
---@field syncSlash OOOODispatcher Commands after `/oooo sync`
---@field syncProbe OOOOSyncProbe
---@field base94 OOOOBase94
---@field versionId OOOOVersionId
---@field syncStore OOOOSyncStore
---@field database OOOODatabaseModule
---@field sync OOOOSync
---@field syncCharacter OOOOSyncCharacter
---@field syncCommands OOOOSyncCommands
---@field syncProtocol OOOOSyncProtocol
---@field syncComm OOOOSyncComm
---@field syncSession OOOOSyncSessionModule
---@field syncPull OOOOSyncPullModule
---@field syncPolicy OOOOSyncPolicyModule
---@field syncPush OOOOSyncPushModule
---@field syncOptions OOOOSyncOptions
---@field addonInventory OOOOAddonInventory
---@field guildChat OOOOGuildChat
---@field mentions OOOOMentions
---@field chatHistory OOOOChatHistory
---@field mainWindow OOOOMainWindow
---@field chatHistoryTab OOOOChatHistoryTab
---@field professionData OOOOProfessionData
---@field gambleData OOOOGambleData
---@field gambleSettle GambleSettleModule
---@field gamble OOOOGambleModule
---@field gambleBook OOOOGambleBookModule
---@field gambleTab OOOOGambleTab
---@field gambleNotice OOOOGambleNoticeModule
---@field teamData OOOOTeamData
---@field teams OOOOTeamsModule
---@field teamClerk OOOOTeamClerkModule
---@field teamChat OOOOTeamChat
---@field teamRoster OOOOTeamRoster
---@field teamRosterTab OOOOTeamRosterTab
---@field adData OOOOAdData
---@field ads OOOOAdsModule
---@field adsPanelLayout OOOOAdsPanelLayout
---@field adsTab OOOOAdsTab
---@field adsPanel OOOOAdsPanel
---@field professionProbe OOOOProfessionProbe
---@field professionScan OOOOProfessionScanModule
---@field professionRecipes OOOOProfessionRecipes
---@field professionNames OOOOProfessionNamesModule
---@field professionSearch OOOOProfessionSearchModule
---@field professionSearchTab OOOOProfessionSearchTab
---@field professionRoster OOOOProfessionRoster
---@field professionRosterTab OOOOProfessionRosterTab
---@field version string|nil Version of this release (Changelog/ChangelogData.lua, generated)
---@field changelog OOOOChangelogRelease[]|nil The release notes, newest first (the same file)
---@field changelogWindow OOOOChangelogWindow
---@field dbIsNewer boolean|nil true when the saved variables are from a newer addon version and were left alone

local defaults = {
  profile = {
    general = {
      optAlias = true,
      emojiSize = 32,
      emojiStandard = true,
      teamAliases = true,
      emojiChannels = {
        guild = true,
        party = true,
        raid = true,
        officer = true,
        say = false,
        general = false,
        trade = false,
      },
    },
    emoji = {
      disabled = {},
    },
    sync = {
      tables = {},
    },
    mentions = {
      watch = "",
      notifyOnLogin = true,
    },
    window = {
      width = 860,
      height = 540,
    },
    changelog = {},
    ads = {
      panelEnabled = nil,
      panel = {},
    },
  },
}

---@class OOOOAddon AceAddon-3.0 object with AceConsole-3.0 mixed in
---@field Print fun(self: OOOOAddon, ...: any)
---@field RegisterChatCommand fun(self: OOOOAddon, command: string, handler: string|function)
---@field UnregisterChatCommand fun(self: OOOOAddon, command: string)
---@field SetOptAliasEnabled fun(self: OOOOAddon, enabled: boolean)
---@field NewModule fun(self: OOOOAddon, name: string, ...: string): table
local addon = LibStub("AceAddon-3.0"):NewAddon(addonName, "AceConsole-3.0")
ns.addon = addon

-- AceConsole's Print prefixes tostring(self), which AceAddon maps to the long addon name.
-- The metatable belongs to this addon object alone; addon.name stays as it is, because
-- AceAddon uses it as the registry key and for module names.
getmetatable(addon).__tostring = function()
  return "OOOOgc"
end

function ns.print(text)
  addon:Print(text)
end

ns.slash:Register("opt", "opt - open the settings window", function()
  ns.optionsWindow:Open()
end)

---The short slash command, without the slash, that does the same as `/oooo opt`
local OPT_ALIAS = "opt"
---True while `/opt` is registered with the game
local optAliasRegistered = false

---Handles `/opt`. The setting is checked again because the command can outlive the setting until a reload.
local function onOptAlias()
  if ns.db.profile.general.optAlias then
    ns.optionsWindow:Open()
  else
    ns.print("/opt is turned off. Use /oooo opt.")
  end
end

---Turns the `/opt` alias of `/oooo opt` on or off and saves the choice.
---@param enabled boolean
function addon:SetOptAliasEnabled(enabled)
  ns.db.profile.general.optAlias = enabled
  if enabled then
    if not optAliasRegistered then
      self:RegisterChatCommand(OPT_ALIAS, onOptAlias)
      optAliasRegistered = true
    end
  elseif optAliasRegistered then
    -- AceConsole clears the game's lookup cache `hash_SlashCmdList` and throws when the client has none.
    -- Its presence on Forever was not checked; without it the command stays until the next reload.
    if type(_G.hash_SlashCmdList) == "table" then
      self:UnregisterChatCommand(OPT_ALIAS)
      optAliasRegistered = false
    else
      ns.print("/opt stays until the next /reload.")
    end
  end
end

---Called by AceAddon on ADDON_LOADED for this addon, when the saved variables are available.
function addon:OnInitialize()
  -- `true` selects one "Default" profile shared by all characters of the account
  ns.db = LibStub("AceDB-3.0"):New("OOOOguildcompanionDB", defaults, true)
  -- The layout version and the migration steps are in Database.lua
  if ns.database.migrate(ns.db, math.random) then
    -- SyncCharacter.lua loads after this file, so its function is looked up at the call
    ns.sync:Initialize(ns.db.global.sync, GetServerTime, math.random, function()
      return ns.syncCharacter.playerName()
    end, function()
      return ns.guildState:IsOfficer(ns.syncCharacter.playerName())
    end)
    -- Before the settings window is built, so that the table has its entry on the Sync page
    if ns.db.global.debugTable == true then
      ns.syncCommands.EnableDeveloperTables()
    end
  else
    ns.dbIsNewer = true
    self:Print("The saved data is from a newer version of the addon. Update the addon; the shared database is off.")
  end

  ns.optionsWindow:Register()
  self:RegisterChatCommand("oooo", "OnSlashCommand")
  self:SetOptAliasEnabled(ns.db.profile.general.optAlias)
end

---Called by AceAddon on PLAYER_LOGIN. By now every file has registered its guild callbacks.
function addon:OnEnable()
  -- Without a usable database nothing is sent or taken
  if not ns.dbIsNewer then
    -- Before the session: the mention list follows the records that the session brings
    ns.mentions.Start()
    -- Before the session: the book of an officer must hear the first bets that the session brings
    ns.gamble.Start()
    ns.gambleBook.Start()
    -- The notices of new bets and of the own dues; its first check runs some seconds after the login
    ns.gambleNotice.Start()
    -- Before the session: the clerk of an officer must hear the alias requests that the session brings
    ns.teams.Start()
    ns.teamClerk.Start()
    ns.ads.Start()
    ns.syncSession.Start()
    ns.adsPanel.Start()
  end
  ns.guildState:Start()
  -- Alt+O for the addon window, on the first login only
  ns.mainWindow:ApplyDefaultKey()
  -- From here its start delay runs: no item name is requested in the first seconds after the login
  ns.professionNames.Start()
  -- Does nothing unless the probe `professions login` was armed
  ns.professionProbe.StartLoginWatch()
end

---Handles `/oooo <command>`: the first word selects a handler in `ns.slash` (Slash.lua).
---@param input string Text after the slash command
function addon:OnSlashCommand(input)
  ns.slash:Dispatch(input)
end
