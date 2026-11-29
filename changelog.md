# Changelog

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
