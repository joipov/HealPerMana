# Changelog

## 1.4.2

Profile strings are read as data, and the list is never stale after the addon was off.

### Fixed

- Importing a profile string only reads data now. Before, a pasted string ran as Lua code.
- X and Y boxes in settings always change their own setting. Blizzard reuses settings rows between addons, so a box could write to another row's setting.
- The X and Y numbers follow the mover while you drag it.
- Spells, gear, or talents that changed while the addon was off show up when you turn it on again.
- `/hpm reset` also restores the sort order and the talent panel.
- A saved window anchor the client does not know falls back to the default.

## 1.4.1

Maintenance release. Nothing changes in play.

### Changed

- The release build uses the current GitHub checkout action.

## 1.4.0

A talent simulator sits next to the list.

### Added

- **Talent panel** with your class's trees. Left click adds a point, right click removes one, up to 51 points. The **Talents** button on the title bar hides it.
- **Simulate** starts from an empty tree. While simulating, **Clear** empties it and **My build** goes back to your own talents.
- The list shows mana, heal, and heal per mana for the simulated build, and a **+/-** column shows the change against your own talents.
- Healing talents that are not a flat percentage, such as procs and Spirit scaling, are named under the list as not included.

### Changed

- The window is always movable. Drag the list or the talent panel to move both.

### Removed

- **Lock position** and `/hpm unlock`.

## 1.3.5

The X and Y settings rows no longer break the Blizzard settings list.

### Fixed

- Pixel offset rows create the settings callback handles Blizzard expects, so opening settings no longer errors.

## 1.3.4

The window can be locked, `/hpm` no longer turns a disabled addon back on, and settings can be reset.

### Added

- **Lock position** in settings and `/hpm unlock`. The title-bar X/Y boxes hide while locked.
- **Reset settings** in the panel and `/hpm reset`.

### Changed

- `/hpm` while the addon is off opens settings instead of enabling it.

## 1.3.3

Settings and the window position can be copied as a string and pasted on another character or computer.

### Added

- **Export profile** and **Import profile** in settings. Import reloads the UI.

## 1.3.2

Settings no longer indent Unlearned, X, and Y under the minimap button.

### Changed

- Feature rows grey out when the addon is off. They stay full-width. The minimap button is last and stays clickable.

## 1.3.1

The list window can be placed by typing X and Y, on the title bar and in settings.

### Added

- **X** and **Y** pixel offsets in settings, and the same boxes on the window. Dragging the title bar updates them. Values are whole pixels.

## 1.3.0

Every class can open the heal list. A rank is kept when the client tooltip states a heal or an absorb and the spell costs mana.

### Added

- Learned mana heals and absorbs from the spellbook, on any class.
- Tooltip totals for a direct heal plus its heal over time, a two-target heal, chain falloff, a channel, and an absorb plus a heal.
- `/hpm debug` lists spellbook spells that mention healing or absorbing but did not parse.

### Changed

- The window opens on every class.
- Unlearned ranks stay limited to the class you are logged in as.
- Spell IDs added from the Forever client are only ids. Heal, mana, and cast still come from the client at scan time.

### Removed

- The priest-only message.

## 1.2.6

Re-checked against the current Forever client; no code change was needed.

### Changed

- Verified against Forever client 1.60.1.70862.

## 1.2.5

A hidden mana cost can no longer stop the heal list scan.

### Fixed

- Reading a spell's mana cost is guarded the same way as in Spell Resources, so a cost that is hidden in combat is skipped instead of stopping the scan.

### Changed

- **Minimap button** stays active while the addon is off.

## 1.2.4

The minimap button tooltip is shorter.

### Changed

- The minimap button tooltip says the button opens settings.

## 1.2.3

The heal list is built once until your spells or a setting changes.

### Changed

- Opening the window again uses the list from the last scan.
- The minimap button uses the same launcher as the other Joipov addons.

## 1.2.2

The login line shows the addon name and version. The Joipov name color is a brighter violet.

### Changed

- The login line reads Joipov <name> (v<version>). The name and version come from the TOC, so they never drift. The version is a different color.
- Joipov is now a saturated violet.

## 1.2.1

Heal text parsing is more accurate for Renew, Power Word: Shield, Holy Nova, and grouped numbers.

### Fixed

- **Renew** parses again: the heal text puts "damage" between the amount and "over", which the old pattern missed.
- **Power Word: Shield** parses again: it absorbs, and the old pattern only matched "absorb" or "absorbs" with no suffix.
- **Holy Nova** and Prayer of Healing use the group heal range, not the damage range that is named first.
- Numbers with thousands separators (such as "1,966 to 2,195") are parsed correctly.

### Changed

- The minimap position is stored in LibDBIcon's own table, so dragging the button with LibDBIcon keeps its place, and the built-in button uses the same value.
- The addon loads only on the `forever` game type.

### Removed

- The unused locale loader (`Locales.lua`) and `ns.TryPlayerMana`.

## 1.1.5

Penance ranks are in the heal list.

### Added

- Penance ranks 1–4. The heal column is the full channel, three bolts for one mana cost.

## 1.1.4

Settings use the same wording as the other Joipov addons.

### Changed

- **Enable Heal Per Mana Table** says it shows the heal rank window.
- **Minimap button** is sentence case.
- The other rows grey out while the addon is off.

## 1.1.3

The minimap button is on by default. The addon compartment opens settings.

### Changed

- **Minimap Button** sits under Enable and starts on. Click opens settings. `/hpm` still toggles the list.
- The button uses LibDBIcon when that library is loaded, and the same frame name when it is not, so the default minimap and the addon compartment can show it.

## 1.1.2

Heal, mana, cast, and rank come from the client each time the list is drawn.

### Changed

- A value the client does not return shows N/A.
- Opening or sorting the list reads the client again.
- The addon list groups this under Joipov Tools. The list name has no Joipov prefix.

### Removed

- Stored Classic heal, mana, and cast numbers.

## 1.1.1

Heal Per Mana loads on its own. Chat lines no longer go through another addon.

### Changed

- Chat lines are printed by this addon. One login line tells you `/hpm`.

## 1.1.0

Renamed to Heal Per Mana. The window is the rank list only.

### Changed

- Command is `/hpm`.
- Columns are spell, rank, cast, mana, heal, and heal per mana.

### Removed

- Planner (deficit, time, goal, presets), Fit column, heal bars, filter chips, recommendation card, and pocket HUD.

## 1.0.0

First release for WoW Forever (`camelot`, Interface 16001).

### Added

- Priest heal ranks sorted by heal per mana.
