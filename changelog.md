# Changelog

## 0.1.9 — Danders Frames sync and layout controls (2026-12-31)

**Command change** — Use `/dcf options` or `/decursiveforever options`. DecursiveForever no longer registers `/df`, leaving it available for Danders Frames.

### Danders Frames sync

- Automatically match visible party and raid positions when Danders Frames is installed. Auto is enabled by default. Turn it off under **Layout & Sorting** to use manual settings.
- Follow changes to orientation, visibility, sorting and profiles. Layout changes made in combat apply after combat ends.
- Keep your tile size, spacing, window position and Skip rules. Fall back to manual layout if player frames are missing, duplicated or overlapping.
- Wrap extra pets and friendly focus tiles below the player grid to keep narrow layouts shorter.

### Manual layout and filters

- Sort by roster order, name, role or raid group. Keep yourself first or last, or choose Normal to follow the selected order.
- Choose horizontal or vertical fill, growth direction, reverse order, tiles per row or column, and spacing.
- Align the Priority and Skip fields and add **List help** with examples for names, classes, groups and roles.

### Fixes and performance

- Prevent repeated updates when the options panel refreshes the tile size slider.
- Dismiss outdated tooltips when tiles are reassigned and hide the move handle when all units are skipped.
- Confirm when `/dcf rescan` is queued until combat ends.
- Combine rapid layout changes into one refresh, skip unnecessary manual sorting during sync and release temporary roster data sooner.

## 0.1.8 — Class-specific dispel filtering, range detection and performance improvements (2026-12-14)
- Filter the native aura display to harmful dispel categories supported by the character's currently detected cure spells. Unrelated buffs such as Prowl and unsupported dispel types are excluded; for example, Purify displays Disease and Poison, while Cleanse also supports Magic.
- Apply the same cure-category whitelist to readable aura scans, tooltips and the empty-tile click guard. Scan beyond the first aura to find an applicable affliction.
- Refresh the native filter alongside spellbook and secure-action updates, including changes to known cures and supported pet spells.
- Add spell-specific range indicators: dimmed afflicted tiles with a red cross when out of range, an amber exclamation mark for partial range, and range status in the existing tooltip. Unknown range results are not treated as confirmed out of range.
- Use explicit unit-targeted secure cast actions without an implicit self-cast fallback. Suppress confirmed out-of-range and empty-tile clicks outside combat while retaining secure combat and battleground casting.
- Optimize range polling: check readable afflicted units every 500 ms, stop when no readable afflictions remain, and use staggered one-second-per-unit range checks when aura data is unavailable. Stop all range polling when the tile window is hidden and deduplicate probes for shared cure spells.
- Retain the compact single tooltip, configurable cure bindings, native affliction display, and existing sound alerts.

### Clicks and spell detection

- Outside combat, check all readable debuffs for one the clicked spell can remove. For example, Remove Curse stays inactive when the only debuff is Poison. Keep hostile dispels and charm actions available when there is no friendly debuff.
- Repair duplicate saved bindings and show the assigned actions in the tooltip and `/df spells`.
- Accept manual overrides only for known spells registered for that dispel type. Use `/df spell DISEASE reset` to restore automatic selection for Disease. The Bleed slot remains reserved until a verified cure is available.
- Refresh Devour Magic when a Warlock’s pet dies or revives. Defer secure changes until combat ends.

### Performance and stability

- Combine roster, spellbook and pet updates that arrive in the same frame. Skip unchanged rosters and rewrite only secure actions that have changed.
- Reuse curse sound registrations and process up to two units per batch when the roster changes. Discard obsolete pending work and retry failed registrations.
- Disable unused aura slots when the group shrinks.
- Defer tile creation after a reload in combat and resume pending spellbook scans when combat ends. Block both the minimap toggle and `/df` visibility changes during combat.
- Use the player’s actual raid subgroup for player and pet priority and skip rules. Preserve the saved tile position when upgrading from an older layout.

## 0.1.7 — Compact cure tooltip (2026-11-29)
- Restore tooltip ownership when the native aura lookup has no renderable debuff, so idle tiles show the unit name and cure bindings without changing the working debuff tooltip or empty-click guard.
- Suppress cure clicks outside combat when the accessible dispellable-aura query confirms an empty slot; preserve existing actions in combat or when aura state is restricted. Tooltip behavior unchanged.
- Disabled mouse input on the native aura icon so only the unit tile opens a tooltip.
- Added a single native-backed tile tooltip fallback that retains Blizzard’s category header while replacing the aura title and description with unit name and cure instructions. No secondary visible tooltip or guessed category.
- Removed the global aura tooltip post-call and overlapping tooltip routing.
- Kept the tooltip compact, with distinct cure click rows and no duplicate spell names.
- Simplified cure rows to show click plus spell name, with duplicate spell names listed only once.
- Kept the 30 px default tile size, bright dispel overlay, spell scan and retries, saved grip position, and duplicate-name fixes.

## 0.1.6 — Curse alert and taint fix (2026-11-29)
- Verified in game: the tile brightens when a dispellable aura is present.
- Fixed the highlight texture ownership required by Blizzard's aura container API.
- Added a Blizzard-managed bright overlay over the class-colored tile when a dispellable aura is present, without hooking the protected aura button.
- Changed the default tile size to 30 px and migrated the old 20 px default while preserving customized sizes.
- Added a retry for sound registration when Blizzard restricts aura data or spell IDs are not yet available.
- Delayed curse-ID caching until a curse cure is known, preventing an empty login-time spell cache from disabling alerts for the session.
- Documented that sound alerts currently cover known curses; other dispel types need verified aura spell-ID lists.
- Added optional sound notifications when a known curse aura is applied to a monitored unit and a curse dispel is available. The alert can be disabled in Blizzard Options → AddOns and uses a three-second throttle.
- Registered alerts through Blizzard's aura-sound API using the known WoW Forever curse spell IDs.
- Removed script hooks from Blizzard's protected aura buttons to prevent the secret-aura `OnShow` taint error. Blizzard continues to render the dispel-type border on the aura icon.
- Simplified unit hover tooltips to show only loaded cure clicks and a short pointer to the marked dispellable aura.
- Added deferred spellbook retries when login-time APIs return an empty scan, avoiding a false “0 spells checked” result.
- Hid cooldown number font strings as well as using the optional cooldown hide-numbers API, so aura countdown digits stay off on this client.
- Made options and minimap initialization independent of tile-frame creation, and added a guarded legacy Blizzard options registration fallback.
- Reworked the AddOns options page to scroll correctly and moved the tile-size slider and sound toggle above unit filtering controls.

## 0.1.5 — First Release (2026-11-28)
- Added compact Decursive-style dispel tiles for party and raid members, with optional friendly pet and focus tiles.
- Added Blizzard AddOns options for per-type click bindings and unit include, priority, and skip controls. Unit rules support character names, classes, raid groups, and assigned roles.
- Added a 16–40 px tile-size slider; aura countdown numerals are hidden and Blizzard displays its dispel-type border on the aura icon.
- Added an optional sound alert for known Forever curse auras, using Blizzard's aura-sound registration API and a three-second throttle.
- Expanded spell detection to the Forever/Classic cure registry, including disease and poison ranks, enemy-magic dispels, charmed-unit actions, and pet Devour Magic detection.
- Added a draggable LibDBIcon minimap button with saved placement, including migration of the earlier saved minimap angle.
- Added a TGA addon-menu logo registered in the TOC, a GitHub banner, and release installation/configuration documentation.
- Fixed duplicate spellbook matches, the grip's position beside the tile grid, options dropdown refresh compatibility, and a secret-aura taint caused by hooking Blizzard's protected aura button.
- Refreshes focus and party/raid pet tiles when those units change.

## 0.1.4
- Scanned active spellbook entries and matched cure spells by ID or name.
- Added related spellbook entries to the detection message when no cure spell is matched.

## 0.1.3
- Made left-click cast the primary detected cure by default.
- Registered secure tile clicks for mouse-down and mouse-up.

## 0.1.2
- Added class and spellbook-based cure detection.
- Added per-type cure clicks and display controls for rows, spacing, growth direction, scale, and alpha.

## 0.1.1
- Replaced the oversized panel with compact 20×20 Decursive-style unit tiles.
- Added class-colored tiles, client-managed dispel aura icons, party/raid tiles, and a movable grip.

## 0.1.0
- Created the initial Forever API prototype.
