# Changelog

## [v1.1.0] - 2026-12-18

### Added
- **Zone Plan dropdown**: Added a two-column continent-grouped zone picker (**Eastern Kingdoms** and **Kalimdor**) in the Planner window that automatically selects quests, direct lead-in breadcrumbs (e.g. Loch Modan → Badlands), and focused pickup quests for the chosen zone.
- **Dungeons dropdown**: Added a dedicated dungeon picker listing all WoW: Forever dungeons (with **Dire Maul** split into East/West/North and **Stratholme** split into Live/Undead), finding all quests and uncompleted prerequisite chains via QuestieDB.
- **Pre-trip Craft & Auction House prep**: Before leaving town, the route now identifies non-farmable quest items across selected quests and follow-up chains (e.g. *Frost Oil*, *Gyrochronatom*), directing you to craft them if you know the recipe or buy them from a faction capital Auction House. Items farmable inside the target zone (e.g. *Buzzard Wings*) are excluded.
- **Optional Multi-Zone Chains toggle**: Added a checkbox to include/exclude long multi-zone chains (e.g. *Pearl Diving*, *Myzrael*) while keeping direct lead-ins by default.
- **Faction-only tags**: Quest log, available quests, planned route, Route Guide, and the dungeon menu now label faction-locked quests and dungeons with blue `(Alliance only)` or orange `(Horde only)` tags (including Forever Skyborne races).
- **Dungeon previews & completed checklists**: Selecting any dungeon now previews quests above your level (`[Lv XX+]`), keeps completed quests/pre-quests visible grayed out as `[Done]`, and marks long solo pre-quest chains (e.g. Tirion Fordring / *In Dreams*) as `[Optional]`.

### Changed
- **Smart faction capital AH selection**: Always uses faction capital Auction Houses (never the neutral Booty Bay AH). Prefers the capital you are already in, then any capital you can Hearthstone or Mage-teleport to right now, then the capital closest to your target zone/dungeon.
- **Compact, taller Planner layout**: Moved `Zone Plan...` and `Dungeons...` buttons below the title with dynamic widths, split the summary bar onto two lines so `Speed:` sits cleanly on its own line, and resized tabs/buttons to prevent clipping.
- **Start Route gating**: The Route Guide HUD, minimap left-click, and `/fqrp` now keep the Planner window as default until you explicitly click **Start Route**.
- **Performance**: Cached `zoneOrSort` QuestieDB index and dungeon scan results, and skipped redundant flight-point detour simulation on large dungeon routes.

### Fixed
- Filtered available quests and chain follow-ups strictly through Questie's Forever eligibility rules (`hiddenQuests`, `autoBlacklist`, repeatable, PvP, SoD rune, and Tier 0.5 / Dungeon Set 2 exclusions).
- Fixed unrelated world-drop quests (*A Donation of Mageweave*) and multi-zone scavenger hunts (*Sweet Amber*) from being pulled into zone routes.
- Fixed craftable limited-supply items like *Gyrochronatom* triggering mid-zone vendor flights instead of town AH/craft prep.
- Fixed opposite-faction dungeons (*Shadowfang Keep*, *Ragefire Chasm*, *The Stockade*) so they display from the appropriate faction perspective without suggesting enemy Hearthstones or flights.
- Fixed cross-dungeon prerequisite leakage (e.g. Scholomance quests inside Stratholme) and missing `zoneOrSort` IDs for **Sunken Temple**, **Uldaman**, **Gnomeregan**, and **Razorfen Kraul**.
- Fixed Horde Hearthstone resolution for neutral hubs (*Booty Bay*, *Gadgetzan*, *Everlook*, *Light's Hope Chapel*) and added missing faction inns.
- Removed debug/status chat prints during routine zone and dungeon planning.
