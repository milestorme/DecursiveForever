# Decursive Forever — WoW Forever 1.60.1

![Decursive Forever banner](GitHub-Banner.png)

A compact dispel helper for WoW Forever. Decursive Forever displays adjustable, class-colored unit tiles, shows Blizzard's dispel-type border on the aura icon, and assigns known cure spells from your active spellbook.

## Features

- Supports party and raid members, with optional friendly pet and focus tiles (up to 81 tiles).
- Lets you include or exclude pets and friendly focus, prioritize units, and skip units from **Esc → Options → AddOns → Decursive Forever**. Rules can match a character name, class, raid group, or role.
- Scans the current character's spellbook and refreshes after spell, talent, and pet changes. It also checks the pet spellbook for Warlock's Devour Magic.
- Uses the Forever/Classic spell registry for Magic, Curse, Poison, Disease, Enemy Magic, and Charmed actions. It selects the strongest known spell for each type.
- Lets you customize the click combination for each dispel type in **Esc → Options → AddOns → Decursive Forever**.
- Defaults to 30-pixel tiles; adjust from 16 to 40 pixels in the same options panel. Existing custom sizes are preserved, while the earlier 20-pixel default migrates to 30. Aura countdown numerals are hidden; Blizzard brightens the class-colored tile and marks the dispellable aura when a cure is needed. Hover a unit tile for one compact tooltip showing the unit, the active debuff type, and distinct cure spells with their clicks.
- Can play a sound for known Forever curse auras when a curse cure is available. Sound alerts are enabled by default, can be turned off in the options panel, and use a three-second throttle. Registration retries if the client is temporarily restricting aura data.
- Filters affliction indicators to harmful aura categories supported by your detected cures (for example, Purify shows Disease and Poison, not Magic or Curse). Unrelated buffs are excluded.
- Shows spell-specific out-of-range indicators and uses explicit unit-targeted cure actions without an implicit self-cast fallback. Range polling runs only for readable afflicted units, with a staggered fallback when aura data is unavailable, and stops when the tiles are hidden.
- Keeps left-click as a primary known cure when no cure type is assigned to left-click.
- Includes a draggable minimap icon using the same angle-based placement as ClickLinks: left-click to show or hide the tiles; right-click to open addon options. Its position is saved across reloads and logouts.
- Includes a small movable grip beside the first tile and layout controls for rows, spacing, direction, scale, and alpha.

## Default dispel clicks

| Dispel type | Default action |
| --- | --- |
| Magic | Left click |
| Curse | Right click |
| Poison | Middle click |
| Disease | Shift + left click |
| Bleed | Shift + right click |
| Enemy Magic | Ctrl + left click |
| Charmed | Ctrl + right click |

Each type can be assigned to left, right, or middle click with Shift, Ctrl, or Alt. Set the combinations in the Blizzard AddOns options panel. Changes to secure actions require leaving combat. The options menu prevents assigning one combination to more than one type. The Bleed slot is reserved until a verified cure is available. Duplicate saved clicks are reassigned to free combinations on load.

## Unit controls

In the same options panel, enable or disable friendly pets and your friendly focus target. Use the priority and skip fields to manage which tiles appear and in what order. Enter comma-separated names or selectors such as `class:PRIEST`, `group:2`, or `role:TANK`. Prioritized matches appear first (the player stays first by default); skipped matches are omitted. Tile size, unit, and secure-click changes apply out of combat.

The addon supports dispelling in combat and battlegrounds. When the client restricts access to aura details, the native aura container uses the character-specific dispel-category filter and the addon avoids reading protected values or hooking protected aura buttons. Range-only markers may also appear on unaffected units when aura details are unavailable. Outside combat a friendly cure requires a matching debuff when the aura list is readable. Secure click bindings are configured outside combat; confirmed empty or out-of-range click suppression is also limited to outside combat. Current Forever sound coverage uses known curse spell IDs; Magic, Poison, Disease, and Bleed sound coverage still needs verified spell-ID lists. Tiles cannot safely be hidden dynamically from protected aura state; Blizzard's aura container displays the dispellable aura icon when present. Enemy Magic and Charmed spells are recognized and mapped, but their situation-specific indicators and filtering are not part of this prototype.

## Commands

- `/dcf` or `/dcf toggle` — show or hide the dispel tiles.
- `/dcf options` — open the addon options.
- `/dcf spells` — print the current cure assignments.
- `/dcf rescan` — rescan the spellbook.
- `/dcf spell <type> <spell name>` — select a known, registered cure for its supported category, for example `/dcf spell DISEASE Purify`. Use `/dcf spell DISEASE reset` to restore automatic selection.
- `/dcf rows 1-20` — set the number of tiles per row or column.
- `/dcf spacing 0-20` — set the gap between tiles.
- `/dcf grow up` or `/dcf grow down` — choose grid growth direction.
- `/dcf scale 0.6-1.5` — set the tile group scale.
- `/dcf alpha 0.1-1.0` — set the tile group opacity.
- `/dcf lock` or `/dcf unlock` — lock or unlock the movable grip.

## Install

1. Extract the `DecursiveForever` folder from the release ZIP.
2. Copy it to `World of Warcraft/Interface/AddOns/` in your WoW Forever installation.
3. Restart the game or use `/reload` and enable **Decursive Forever** from the AddOns list.

## Release contents

- `Logo.tga` — addon-menu and minimap icon.
- `GitHub-Banner.png` — README and project banner.
- `changelog.md` — release history.
- `Sounds/AfflictionAlert.ogg` — the curse alert sound.
- `Sounds/CurseAuraSpellIDs.lua` — spell IDs used by Blizzard's aura sound registrations.
- `Sounds/Decursive-GPLv3-LICENSE.txt` — license for the bundled alert sound and derived spell list.

This release is **0.1.9**. It is an early WoW Forever-specific prototype. Sound alerts currently cover known curse aura IDs only; the broader Decursive feature set, including complete Magic, Poison, Disease, and Bleed alert coverage, profiles, custom affliction filters, history, and localization, is not included.

## Matching party frames

Open `/dcf options` or `/decursiveforever options`. The old `/df` shortcut is free for Danders Frames. Scroll to Layout & Sorting outside combat. Left-click to advance a setting or right-click to go back.

**Danders Frames sync** defaults to Auto. With Danders Frames 6.3.0 installed, tiles follow visible player positions after sorting, roster and profile changes. Combat changes wait until combat ends. Tile size, gap and window position remain independent. Skip still applies. Pets and friendly focus extras follow the player grid. If any included player is missing or the layout is unavailable, manual settings take over. Pinned duplicates are ignored. The grid compresses empty rows and columns.

Turn sync Off for manual sorting, priority and growth settings. For a vertical party, choose Fill Down / up, Grow Down, 5 tiles per column and Player Normal. Turn off pets and focus. Clear both lists and click Apply unit lists. Choose Role for tank, healer, damage, then unassigned, or Roster for game order. Role sorting depends on assigned roles. Name and Raid group are also available. This is a manual match.

For a fixed group, enter names in frame order in Priority, including your own. Use commas. The first matching rule wins, then the chosen sort breaks ties, then roster order. Skip removes matches even if prioritised. Reverse flips the order except for a pinned player. Hover over List help for examples.
