# Changelog

<!-- The addon shows this file in its "What's new" window: scripts/release_tool.py
turns it into Addon/Src/Changelog/ChangelogData.lua. Keep the form:
"## <version> (<date>)", "### <section>", and items that start with a
**bold heading** followed by the explanation. `Backticks` mark commands. -->

## 2026.12.4 (2026-12-19)

### Guild Ads

- **Create personal ads.** All guild members can open the Ads tab in
  `/oooo` and click "+ New personal". Your characters on this account share
  these ads and their posting timers, including Trade. Neither syncs with
  the guild. Click a posting button to send the message to chat.
  Officers can still use "+ New message" to create a shared guild ad.
- **Tell personal and guild ads apart.** Personal ads and their posting
  buttons are sky blue. Guild ads use brown and gold. Each button shows
  the channel initial alongside the timer. Use `/oooo ads` to show or hide
  the posting panel.
- **Hiding an ad now works.** Clear "Active" and click "Save" to remove
  the ad's posting buttons. Check it again and save to bring them back.
  The panel also updates when another officer hides or restores a guild ad.

### Addon Window

- **Fixed stray button icons.** Buttons in the addon window no longer
  pick up icons left behind by other addons.

## 2026.12.3 (2026-12-16)

### Guild Professions

- **Create an Auctionator shopping list.** If you have Auctionator enabled,
  select a recipe in the Recipes tab (`/oooo`) and click "Shopping list"
  below the materials. The new list includes the quantities needed for one
  craft. If a list already has the recipe's name, Auctionator adds a number
  to the new list's name and keeps the original intact.

## 2026.12.2 (2026-12-10)

### Guild Professions

- **See who can learn a recipe.** In the Recipes tab of the addon window
  (`/oooo`), selecting a recipe now shows a "Players who do not have this
  recipe" list below "Known by". It lists guild members who have that
  profession, have scanned their recipes, do not know the recipe yet, and
  have a high enough skill level to learn or use it (using WoW: Forever
  recipe skill requirements from ForeverDB.net).

### Guild Ads

- **Overdue button blink reminder.** Out of combat, when an available Trade
  or General chat button on the floating ads panel has not been posted for
  over 20 minutes, it gently pulses to white and back to its channel color.
  Only one button blinks at a time, preferring Trade over General when
  available.

## 2026.12.1 (2026-12-04)

### Guild Ads

- **Synchronized guild advertisement messages.** Officers can add, edit,
  hide, and delete recruitment messages in the new crown-prefixed "Ads" tab
  of the addon window (`/oooo`), choosing which channels each message is
  meant for (Party/Raid, General, Trade). Updates sync automatically to all
  guild members, with only officer accounts allowed to edit or serve them.
- **Compact floating posting panel.** Active messages appear as a compact
  floating panel with one-click, color-coded buttons per configured channel
  showing either "post" or the time since the last post, with full message
  previews in the tooltip and screen-edge snapping via a narrow drag bar.
  Party/Raid and General timers are tracked locally per player, while Trade
  timers sync across the guild per message. The panel is on by default for
  officers and off for regular members; toggle it in the General tab of the
  settings (`/oooo opt`) or with `/oooo ads`.

## 2026.11.12 (2026-11-24)

### Addon Window

- **A key opens the addon window.** Alt+O opens and closes it. The key
  bindings of the game list it as "Show OOOO Window" in the section AddOns,
  where you can choose another key. If Alt+O is already in use, the addon
  leaves it alone and tells you once.
- **Sync status visible** in the status bar of the OOOO main window, if sync is in progress.

## 2026.11.11 (2026-11-23)

### Character Teams

- **Chat shows who is behind a character.** The officers group the characters
  of one player into a team with an alias, a short name. Guild, officer, say,
  party, and whisper chat show the alias in front of the text, for every
  character of the team. The General tab of the settings turns it off.
- **You can choose the alias of your team.** Once an officer has put your
  character into a team, type `/oooo alias <text>` or use the General tab of
  the settings. The new alias shows when an online officer's addon has taken
  it. `/oooo alias` alone shows the alias that you have. The officers can
  replace an alias that is not acceptable with their own.
- **Officers have a roster tab.** The new tab with the crown lists the guild
  roster and makes the teams: select a character, click "Group with another
  character", and click the other character of the same player. Characters
  that use the addon on the same account as a member of a team are found
  automatically and marked "(suggested)" until an officer assigns them.

## 2026.11.10 (2026-11-22)

### Guild chat

- **Missing lines are found and filled.** The stored guild chat could keep a
  hole: a line that everybody else had and that never arrived, also when you
  were online. The addon now compares with the other members how many lines
  each holds per hour of the last two days, and fetches the lines that it
  lacks. It does this in the background, about every half hour, and for lines
  that are at least 20 minutes old. Members with an older version of the addon
  are not asked; everything else works with them as before.

### Shared guild data

- **Long messages no longer break each other.** When the addon sent two long
  messages to the guild at once, their parts could arrive mixed, and both were
  lost. The data came later by another way, often minutes later. Long messages
  now leave one after the other.

## 2026.11.9 (2026-11-22)

### Emoji

- **New and changed guild emoji.** The emoji of the guild Discord were imported
  again. New: demonbro, ew, greedy, jesus, jew, nocomment, scared, smart, sus,
  and umm. Renamed: big_league is now bigleague, and heardutalkinshit is now
  heardutalkingshit. Gone: __, destrpot, hastepot, holy_leader, and smudgecat.
- **Some standard emoji.** Chat now also shows a few standard emoji of Discord
  when you write their name: alien, atm, beer, brain, clown, credit_card, eyes,
  fire, fish, flag_ba, foot, ghost, heart, joker, kiss, lock, moai, nose, ogre,
  orangutan, punch, rofl, scroll, skull, sound, tongue, and wood. No colons are
  needed. "Show the standard Discord emoji" in the settings (`/oooo opt`, tab
  "General") turns them off.
- **One texture for all emoji.** The addon draws every emoji from one shared
  image instead of a file per emoji. Emoji in chat look and work as before.

## 2026.11.8 (2026-11-21)

### Gambling

- **A pool among guild members.** The new tab "Gambling" (`/oooo bet`) lists the
  bets that the officers have opened. An event has outcomes with a chance in
  percent, for example "Nota becomes pink today, 60%". Put gold on one or more
  outcomes until the event closes; you can change or take back a stake until
  then. Nothing is paid in advance. There is no bookmaker and no stake is
  multiplied: those who were right share the gold of those who were wrong.
- **What you can win.** The winners are paid from the stakes of the losers,
  after a tenth of it for the guild bank. If nobody lost, nobody wins anything.
  The chance only sets a ceiling for a stake: 30 gold on a 60% outcome get at
  most 20 gold. When the losers staked less than all winners could get, every
  winner gets the same part of the ceiling; when they staked more, the losers
  keep the rest. An officer can set a lower ceiling for an outcome under 20%,
  and the tab shows it.
- **An officer must be online.** A bet counts once the addon of an officer has
  received it before the close. The tab shows "waiting for an officer" and then
  "accepted". Place bets early: with no officer online until the close, a bet is
  too late.
- **Who owes whom.** After an officer has set the results, the tab shows what
  you get or pay and to whom, such as "give 20 gold to Nota Scam". The addon
  moves no gold: trade or mail it yourself. Who received gold presses
  "Received", and everybody sees which dues are confirmed.
- **Notices.** A chat line tells you of a new bet and of your dues after a
  result, each once. Click the link in it to open the tab.
- **For officers.** "New event" opens a bet with its outcomes, the close, and
  the highest stake. "Lock now" closes it early, "Resolve" sets the results and
  the officer who takes the share of the guild bank, and "Cancel event" ends it
  so that nobody owes anything.

## 2026.11.7 (2026-11-20)

### Members

- **Profession icons.** The tab "Members" shows an icon for each profession of a
  member instead of its name. The two numbers in the icon are the skill (white)
  and the highest skill of the learned rank (silver). Point at an icon to read
  the name of the profession. The icons of a member are in the order of the
  profession names.
- **Easier to read lines.** Every second line has a silver background, and an
  offline member is marked with "(offline)" and grey icons.
- **No recipe count.** The count of shared recipes in brackets is gone.

### Emoji

- **Choose the chats with emoji.** The settings (`/oooo opt`, tab "General")
  have a checkbox for each kind of chat: guild, party, raid, officer, say,
  General, and Trade. Guild, party, raid, and officer are on; turn the others on
  when you want emoji there too. Raid warnings follow the raid checkbox.

## 2026.11.6 (2026-11-19)

### Addon versions

- **Who runs which version.** `/oooo versioncheck` prints the addon version of
  every online guild member. In a party or raid it prints only the guild members
  of your group. A member whose addon has been silent for some hours is shown
  with the time it was last seen, and a member without the addon as "no addon
  seen". Members with a version before 2026.11.6 do not tell their number yet.

### Guild chat

- **A clicked mention is easier to find.** The line of a mention that you click
  in the guild chat history now has a silver background and keeps its green
  text, instead of turning yellow.

## 2026.11.5 (2026-11-19)

### One window

- **One window for everything.** `/oooo` opens the addon window. The guild chat
  history, the recipe search, and the new member list are tabs of it. The window
  can be moved and resized, and it opens with the tab that you used last. The
  commands `/oooo chat` and `/oooo prof` are gone.
- **Members and their professions.** The new tab "Members" lists every member
  who shares professions, with each profession, its skill level, and the count
  of shared recipes. Pick a profession to see only its members, the highest
  skill first.

## 2026.11.4 (2026-11-19)

### Guild professions

- **A clearer recipe detail.** The detail of a clicked recipe in `/oooo prof`
  has its own framed field. It shows the icon of the recipe and its name as a
  link: a click opens the link, a shift-click puts it into the chat box. The
  materials are item icons with the needed count; point at one to see the item.
- **The reminder comes reliably.** The reminder to open your profession windows
  was sometimes skipped right after login. It now waits until the game shows
  your skill levels.
- **Who can craft what.** `/oooo prof` opens a window that searches the recipes
  of all guild members with the addon. Type a part of a recipe name, or of a
  material name, or both. A click on a recipe shows its materials and the
  members who know it, online members first. A shift-click puts the item link
  into the chat box.
- **Your professions are shared.** The addon shares the professions and skill
  levels of your character. To share your recipes, open each of your profession
  windows once; the addon reminds you after login. Recipes that you learn later
  are added when you open the window again.

## 2026.11.2 (2026-11-19)

### Guild chat history and mentions

- **Guild chat history.** `/oooo chat` opens the guild chat of the last 14 days,
  also the lines written while you were offline. It opens with the last 100
  lines; scroll to the top to load older ones. Item links in it show their
  tooltip, and emoji are shown like in chat.
- **Mentions.** In the settings (General tab, "Mentions") list your nicknames
  and keywords, separated by commas. A guild chat line with `@` directly before
  one of them is a mention of you, without regard to letter case.
- **Your mentions beside the history.** The history window lists your mentions
  at the right, under "Unread" and "Read". A click scrolls to the line,
  highlights it, and marks it read.
- **A notice for a new mention.** When the sync brings a mention of you that you
  have not seen, the addon prints one line with a link that opens the window.
  With "Tell me after login" on, it also reminds you of unread mentions after
  login.
- **A warning when nobody can share your mention.** When you write an `@`
  mention and no other member with the addon is online, the addon warns you that
  the line is shared only when one comes online.

### Shared guild data

- **Sync in the background.** Members with the addon exchange data over hidden
  addon messages: they find each other after login, request what they miss, and
  send their own changes. Nothing is sent in combat; each kind of data waits for
  its own condition (out of combat, out of a raid, or resting).
- **Guild chat for 14 days.** Guild chat is kept by every member with the addon
  and shared for 14 days, also lines of members without the addon, so that a
  member who was offline gets them later.
- **Characters of one player.** Each member's characters are shared, so that the
  addon can recognise the alts of one player. Nothing shows them yet.
- **Sync status.** `/oooo sync status` shows the state of the shared data and
  the members with the addon that are online.

### Other

- **What's new.** `/oooo new` opens a window with the changes of each version.
  After login the addon prints its version with a link that opens the window.
- **A short command for the settings.** `/opt` opens the settings, like
  `/oooo opt`. It can be turned off on the General tab when another addon uses
  `/opt`.
- **Emoji size.** The size of emoji in chat can be set on the General tab (16 to
  40 px).
