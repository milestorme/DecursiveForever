# Changelog

## 0.1.5 — First Release (2026-11-28)
- Added compact Decursive-style dispel tiles for party and raid members, with optional friendly pet and focus tiles.
- Added Blizzard AddOns options for per-type click bindings and unit include, priority, and skip controls. Unit rules support character names, classes, raid groups, and assigned roles.
- Expanded spell detection to the Forever/Classic cure registry, including disease and poison ranks, enemy-magic dispels, charmed-unit actions, and pet Devour Magic detection.
- Added a draggable LibDBIcon minimap button with saved placement, including migration of the earlier saved minimap angle.
- Added a TGA addon-menu logo registered in the TOC, a GitHub banner, and release installation/configuration documentation.
- Fixed duplicate spellbook matches, the grip's position beside the tile grid, and options dropdown refresh compatibility with Forever's UI API.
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
