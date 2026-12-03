# Feature Specification: Synchronized Guild Advertisement Messages

**Feature Branch**: `001-guild-ad-messages`

**Created**: 2026-12-03

**Status**: Draft

**Input**: User description: "A syncronized table which will contain guild advertisement messages (two or more). Officer-only section to edit the messages. Structure: string text, checkboxes to set where it is best to post (party/raid, general, trade). And a checkbox whether this message is now active or should be hidden. Messages can be added, deleted and activated/deactivated by officers. All guild members can receive the update but only officer accounts can be source of the sync"

## Clarifications

### Session 2026-12-03

- User refinement: Display a floating compact panel with a vertical list (one row per active postable message) and a narrow drag bar on the top or left (whichever side is smaller). Each row contains one button per channel configured for that message; button text shows only the time elapsed since last post or `"post"` if never posted. Mouse-over tooltip shows the target channel and full message text. Keep the panel compact; dragging it to a screen edge (left, right, top, or bottom) snaps it to that side.
- Q: Who should have access to the floating advertisement posting panel, and how should it be toggled? → A: Anyone in `<OO OO>` can access the posting panel; it is enabled by default for officer ranks (top officer ranks 1–2) and disabled by default for regular members, with a checkbox in addon options allowing any guild member to show or hide it.
- Q: Should the "time since last post" timer on each button track only your own posts locally, or be synchronized across `<OO OO>` so everyone sees when any guild member last posted that message? → A: Personal per player (local account-wide) for General and Party/Raid chat (since layers and groups differ per player), and a guild-wide shared synchronized timer for Trade chat so recruiters avoid overlapping Trade posts.
- Q: Since each button's text shows only `"post"` or the elapsed timer, how should buttons for different channels in the same row be visually distinguished, and what should happen when a channel is currently unavailable (e.g., not in a party/raid or outside a city for Trade)? → A: Color-code buttons by channel (`Party/Raid`, `General`, `Trade`) in a fixed column order, and disable/dim buttons when that channel is currently unavailable (never updating the timer on a failed or blocked post).
- Q: Should the guild-wide shared `Trade` timer be tracked separately for each advertisement message, or as one shared guild `Trade` timer across all advertisement messages? → A: Per-message shared `Trade` timer — each message row tracks when that specific message was last posted to Trade by any `<OO OO>` member.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Officers Create and Manage Guild Advertisement Messages (Priority: P1)

An officer of `<OO OO>` opens the officer-only advertisement editor section in the addon window to maintain the guild's recruitment and advertisement messages. The officer can create two or more messages, edit the message text, mark which chat contexts each message is best suited for (Party/Raid, General, Trade), toggle whether each message is active or hidden, and delete messages that are no longer needed.

**Why this priority**: Authoring and maintaining the list of advertisement messages is the foundational capability; without officer-authored messages, there is nothing to synchronize or display.

**Independent Test**: Log in on an officer character, open the officer-only advertisement section, add at least two messages with different text and channel checkboxes, toggle one active and one hidden, edit one message's text and channels, and delete a message; confirm all changes persist across reloads.

**Acceptance Scenarios**:

1. **Given** an officer of `<OO OO>` opens the addon window, **When** they navigate to the officer-only advertisement editor section, **Then** they see the list of all stored advertisement messages (both active and hidden) and controls to add a new message.
2. **Given** an officer is in the advertisement editor, **When** they add a new message with non-empty text, select one or more target channels (`Party/Raid`, `General`, `Trade`), and mark it active, **Then** the message is saved and appears in the message list with its text, selected channels, and active status.
3. **Given** two or more messages exist in the list, **When** an officer edits a message's text, changes its channel checkboxes, or toggles its active/hidden checkbox, **Then** the updated values are saved immediately and reflected in the list.
4. **Given** a message exists in the list, **When** an officer deletes the message, **Then** the message is removed from the list and does not reappear after reloading the UI.
5. **Given** a non-officer guild member opens the addon window, **When** they view the available sections, **Then** the officer-only advertisement editor section is not visible and they cannot add, edit, toggle, or delete messages.

---

### User Story 2 - Officer-Authoritative Synchronization to All Guild Members (Priority: P1)

When an officer adds, edits, toggles, or deletes an advertisement message, the updated table is synchronized automatically to all online `<OO OO>` guild members (and to members who log in later while an officer is online). Only officer accounts can push updates or serve as synchronization sources; non-officer members receive and store the table locally in read-only fashion and cannot alter or serve authoritative data to others.

**Why this priority**: The core purpose of the synchronized table is keeping every guild member's local copy up to date with officer-approved messages while preventing tampering or spoofing by non-officer accounts.

**Independent Test**: With one officer account and one non-officer guild member account online, create, edit, hide, and delete messages on the officer account; verify the non-officer account receives the exact updated set of messages and that any forged or non-officer update/source attempt is rejected.

**Acceptance Scenarios**:

1. **Given** an officer and a non-officer guild member are both online in `<OO OO>`, **When** the officer adds, edits, toggles active/hidden, or deletes an advertisement message, **Then** the non-officer member's local copy converges to match the officer's message list without manual intervention.
2. **Given** a non-officer guild member was offline when officers updated the advertisement messages, **When** the member logs in while at least one officer is online, **Then** the member pulls the latest advertisement messages from an officer account.
3. **Given** multiple officers are online and edit different messages or update the same message sequentially, **When** synchronization completes, **Then** all officers and members converge to the same consistent state (with the most recent officer edit winning on conflict for the same message).
4. **Given** a non-officer member attempts to send a write or act as a sync source for the advertisement table, **When** any guild member receives that traffic, **Then** the update or source offer is ignored/rejected and local data remains unchanged.
5. **Given** no officer is currently online when a non-officer member logs in, **When** other non-officer members are online with newer data, **Then** the newly logged-in member does not pull advertisement messages from non-officer peers and waits until an officer is available.

---

### User Story 3 - Active vs. Hidden Visibility and Channel Tagging (Priority: P2)

Officers can prepare seasonal, raid-specific, or draft advertisement messages and keep them hidden until ready, or temporarily hide an outdated message without deleting it. Active messages carry clear channel recommendations (`Party/Raid`, `General`, `Trade`) so that guild members (and downstream recruitment tools) only see active messages and know where each message is intended to be posted.

**Why this priority**: Distinguishing active from hidden messages and tagging intended channels turns the raw list into an organized, ready-to-use recruitment library without forcing officers to delete and retype messages.

**Independent Test**: Create three messages—two active (one tagged `General` + `Trade`, one tagged `Party/Raid`) and one hidden—then query/view the active messages on a guild member account and verify only the two active messages are exposed with their exact channel tags, while the officer editor still displays all three with the hidden one clearly marked.

**Acceptance Scenarios**:

1. **Given** an officer marks an existing active message as hidden (unchecked active), **When** synchronization completes, **Then** the message remains visible in the officer editor as hidden, and is excluded from the active messages exposed to guild members.
2. **Given** an officer re-activates a previously hidden message, **When** synchronization completes, **Then** the message reappears in the active messages available to guild members with its preserved text and channel selections.
3. **Given** an active message has specific channel checkboxes checked (e.g., `General` and `Trade`, but not `Party/Raid`), **When** read by a member or filtered by channel, **Then** the message's channel flags accurately reflect only the checked channels.

---

### User Story 4 - Compact Floating Posting Panel (Priority: P2)

A guild member (enabled by default for officer ranks 1–2, or enabled via an options checkbox by any `<OO OO>` member) uses a small, floating panel on screen to post active guild advertisement messages with a single click. The panel displays a vertical list with one row per active message that has at least one configured channel. Each row shows one compact button per configured channel whose label is only the elapsed time since last post (or `"post"` if never posted). Hovering over a button shows a tooltip with the target channel name and the full message text. A narrow drag bar sits along the top or left edge (whichever dimension is smaller) and dragging the panel to any screen edge snaps it cleanly to that side.

**Why this priority**: Turning the synchronized advertisement table into a compact, one-click posting HUD delivers the daily in-game recruitment workflow for officers and volunteer recruiters without cluttering the screen.

**Independent Test**: Enable the posting panel on an officer or member character with two active messages (one configured for General + Trade, one for Party/Raid) and one hidden message; verify only the two active messages appear as rows, each row has only buttons for its configured channels labeled `"post"`, hovering shows the channel and full text, clicking a button posts to that channel and starts the elapsed timer, and dragging to any screen edge snaps the panel to that edge.

**Acceptance Scenarios**:

1. **Given** a character in `<OO OO>` with top officer rank (ranks 1–2) who has not explicitly changed the setting, **When** they log in and active messages with configured channels exist, **Then** the floating posting panel is enabled by default.
2. **Given** a non-officer `<OO OO>` member who has not explicitly changed the setting, **When** they log in, **Then** the floating posting panel is hidden by default, and checking the toggle in addon options displays it.
3. **Given** the floating posting panel is visible with active messages, **When** a user inspects a row, **Then** the row contains one button for each channel checked on that message, showing only `"post"` (if never posted) or the elapsed time since last post, and hovering any button shows a tooltip containing the target channel and full message text.
4. **Given** the floating posting panel is displayed, **When** the user drags it by its narrow drag bar (placed on top or left, whichever side of the panel is smaller) to the left, right, top, or bottom edge of the screen, **Then** the panel snaps to that screen edge and remains compact.

---

### Edge Cases

- **Empty or whitespace-only message text**: Saving a message with empty or whitespace-only text MUST be rejected with clear feedback rather than storing a blank advertisement.
- **Message length limits**: WoW chat messages have a 255-character limit; message text MUST be validated against maximum length so an advertisement cannot exceed what can be posted in chat.
- **No channel checkbox selected**: An officer may save a message with zero channel checkboxes checked (e.g., while drafting or keeping it hidden), or with all three checked; all combinations of the three boolean flags MUST be valid.
- **Officer demotion or rank change**: If a character is demoted below officer rank, the officer-only editor section MUST hide on roster update and any subsequent write attempts by that character MUST be refused.
- **Character outside `<OO OO>`**: A character not in `<OO OO>` MUST NOT see the editor, MUST NOT store or sync guild advertisement messages, and MUST NOT send sync traffic.
- **Deleting the last remaining message**: Deleting all messages MUST leave a valid empty list without errors, and officers can add new messages again afterward.
- **Special characters and chat escape sequences**: Message text containing pipe characters (`|`) or untrusted formatting MUST be handled safely when displayed in UI lists so malformed links or color codes cannot break the interface, while preserving valid plain advertisement text.
- **Combat lockdown**: Opening or updating the editor UI or floating posting panel MUST NOT trigger protected-action failures during combat.
- **No active postable messages**: When zero active messages have at least one channel configured, the floating posting panel MUST remain hidden (or show nothing intrusive) even if enabled in options.
- **Channel unavailable at click time**: When the player is not in a party/raid or not joined to General/Trade in their current zone, the corresponding button MUST be disabled/dimmed and MUST NOT reset the post timer.
- **Panel position and screen resize**: Snapped edge and position MUST remain within visible screen bounds across reloads and viewport changes.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST maintain a synchronized guild-wide table of advertisement messages capable of storing zero, one, two, or more independent messages.
- **FR-002**: Each advertisement message MUST store:
  - A unique stable identifier (so edits, toggles, and deletions target the exact message across replicas).
  - Message text (non-empty string, bounded to at most 255 characters).
  - Three independent boolean channel recommendation flags: `partyRaid` (Party/Raid), `general` (General), and `trade` (Trade).
  - A boolean `active` flag indicating whether the message is currently active (`true`) or hidden (`false`).
- **FR-003**: The system MUST provide an officer-only UI section where officers of `<OO OO>` can view all advertisement messages (both active and hidden), add new messages, edit existing message text, toggle each of the three channel checkboxes (`Party/Raid`, `General`, `Trade`), toggle the `Active` checkbox, and delete messages.
- **FR-004**: The officer-only editor section MUST NOT be visible or accessible to non-officer guild members or players outside `<OO OO>`.
- **FR-005**: Only officer accounts MUST be permitted to create, modify, toggle, or delete advertisement messages; write attempts from non-officer characters MUST be refused locally and rejected remotely.
- **FR-006**: All `<OO OO>` guild members MUST automatically receive updates to the advertisement messages table and persist them in account-wide local storage across sessions.
- **FR-007**: Only officer accounts MUST act as synchronization sources (pushing updates and answering pull/sync requests) for the advertisement messages table; non-officer peers MUST NOT push records or serve as pull sources for this table.
- **FR-008**: Every received advertisement message record MUST be validated on receipt (structure, field types, non-empty text within the 255-character limit, boolean flags, and officer sender authority); invalid or unauthorized records MUST be discarded without corrupting local state.
- **FR-009**: The system MUST expose a read-only query interface returning active advertisement messages (with optional filtering by target channel) so both member-facing views and future recruitment/posting features can consume only active messages without exposing hidden ones.
- **FR-010**: Deleting a message MUST propagate across all synced guild members so deleted messages are removed consistently and do not reappear from stale replicas.
- **FR-011**: The system MUST provide a compact floating posting panel accessible to all `<OO OO>` guild members, enabled by default for top officer ranks (ranks 1–2) and disabled by default for regular members, with a checkbox in the addon's options to show or hide it.
- **FR-012**: The floating posting panel MUST render a vertical list with one row per active message that has at least one configured channel (`Party/Raid`, `General`, or `Trade`), omitting hidden messages and messages with no channels selected.
- **FR-013**: Each row in the floating posting panel MUST contain one compact button per configured channel for that message, color-coded by channel in a fixed order (`Party/Raid`, `General`, `Trade`); button text MUST display only the elapsed time since the last post or `"post"` if never posted, and mouse-over tooltips MUST display the target channel and full message text.
- **FR-014**: Channel buttons MUST be disabled and visually dimmed whenever their target channel is currently unavailable (e.g., not in a party/raid for `Party/Raid`, or not joined to `General`/`Trade` in the current zone), and clicking an unavailable or blocked button MUST NOT update the post timer.
- **FR-015**: The floating posting panel MUST include a narrow drag bar placed along the top or left edge (whichever side is smaller) and MUST snap to the nearest screen edge (left, right, top, or bottom) when dragged to that edge.
- **FR-016**: Post elapsed timers MUST be tracked locally per player (account-wide) for `General` and `Party/Raid` channels, and synchronized guild-wide per message across `<OO OO>` for `Trade` chat so all guild members see the time since any guild member last posted that specific message in Trade.
- **FR-017**: The floating posting panel's visibility preference and snapped screen edge/position MUST persist across reloads and sessions.

### Key Entities

- **Guild Advertisement Message**: A single recruitment/advertisement entry authored by an officer. Attributes:
  - `id`: Stable unique identifier for the message.
  - `text`: Plain advertisement message text (1 to 255 characters).
  - `partyRaid`: Boolean indicating suitability for Party/Raid chat.
  - `general`: Boolean indicating suitability for General chat.
  - `trade`: Boolean indicating suitability for Trade chat.
  - `active`: Boolean indicating whether the message is active (`true`) or hidden (`false`).
- **Guild Advertisement Table**: The synchronized collection of Guild Advertisement Messages owned by `<OO OO>` officers and replicated read-only to all guild members.
- **Post Timestamp Record**: Tracks the most recent post time for a `(messageId, channel)` pair—stored locally per account for `General` and `Party/Raid`, and synchronized across `<OO OO>` for `Trade`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: An officer can add a new advertisement message (text, channel checkboxes, active flag) and save it in under 30 seconds with immediate visual confirmation.
- **SC-002**: When an officer adds, edits, toggles, or deletes a message, 100% of online `<OO OO>` guild members converge to the exact updated message list within the normal sync propagation window without requiring `/reload`.
- **SC-003**: 100% of unauthorized write attempts or non-officer sync source offers for the advertisement table are rejected, resulting in zero unapproved modifications on any guild member's copy.
- **SC-004**: Non-officer guild members see 0 officer-only editing controls and 0 hidden messages when querying active advertisements.
- **SC-005**: Stored advertisement messages survive UI reloads and client restarts with 100% fidelity across all fields (`text`, `partyRaid`, `general`, `trade`, `active`).
- **SC-006**: A recruiter with the floating posting panel open can post an active advertisement to an available channel in 1 click, with the elapsed timer updating immediately locally and (for `Trade`) propagating to online guild members within the normal sync window.

## Assumptions

- **Officer definition**: "Officer" means the guild ranks already recognized as officers by the addon's guild state (Guild Master and officer ranks configured in the addon).
- **Reasonable message count**: A guild maintains a modest number of advertisement messages (typically 2 to 20 messages, well within a single-table sync budget).
- **Account-wide persistence**: Like other guild tables in the addon, the synchronized advertisement table is stored account-wide so all characters of a player share the same synced copy.
- **No automatic expiry**: Advertisement messages remain stored until an officer explicitly hides or deletes them (no automatic age-based expiration).
