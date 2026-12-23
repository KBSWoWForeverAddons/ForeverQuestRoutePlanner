# Changelog

## [v1.5.1] - 2026-12-23

### Fixed
- **Completed `[Done]` steps no longer detour your route**: With **Fresh Preview** unchecked, already-completed quests are now skipped from route tasks so they no longer generate unnecessary travel steps or shift the planner's route starting point (e.g., routing Ironforge → Wetlands → Theramore instead of detouring through Stranglethorn Vale and Booty Bay). Check **Fresh Preview** to see all steps as a fresh character.
- **No travel legs for reference steps**: Optional and opposite-faction reference tasks no longer emit travel steps or advance the planner's simulated position.

## [v1.5.0] - 2026-12-21

### Added
- **Direct Library Book routing**: Route directly to one or more Library Books even with no quests selected, with public API methods `PlanForBook(bookID)` (clears the current plan, computes the optimal route, and starts the Route Guide) and `AddManualBook(bookID)` (adds a book to the current route for batching or combining with quests).
- **Search & add Library Books**: Search for Library Books by name, alias, or ID directly in the Planner window search box and click any match to add it to your route.

### Fixed
- **Nil player position guard**: Fixed a Lua error during route optimization and flight-point insertion when the player's starting position is temporarily unavailable.

## [v1.4.0] - 2026-12-21

### Added
- **Fresh Preview mode**: Toggle `Fresh Preview` in the Planner window (or run `/qrp fresh`) to preview any zone or dungeon from scratch—starting at your faction capital Auction House (**Stormwind** for Alliance, **Orgrimmar** for Horde) with faction flight paths assumed known, while ignoring completed quests, quest log, bags/bank, known recipes, Library Books, and player level.
- **Copy Route export**: Added a **Copy Route** button in the Planner window that opens a selectable text popup with your pre-trip shopping list and numbered route steps with coordinates for easy sharing.

### Changed
- **Target-zone Library Books**: When using Zone Plan, Library Books are now limited to the target zone instead of including books from transit or breadcrumb zones.

### Fixed
- **Multi-line step layout**: Dynamically sized rows in the Planner window so wrapped multi-line steps (such as long pre-trip `AH Buy` lists) no longer overflow into adjacent rows.

## [v1.3.0] - 2026-12-21

### Added
- **Manual quest search & add**: Search quests outside your quest log in the Planner window or via `/qrp add <quest name>` (requires Questie) and add them directly to your route.
- **In-flight route planning**: Detects when you are currently on a flight path and plans the route starting from your flight destination with the remaining flight time included.
- **Cross-zone optional chain surfacing**: Surfaces unselected quest-log quests whose follow-up chains lead into one of your active route zones as `[Optional]` steps (showing the unlocked follow-up quest and zone).
- **CurseForge integration**: Added `X-Curse-Project-ID` metadata (`1892323`) for automated CurseForge releases.

### Changed
- **Renamed to Quest Route Planner**: Renamed the addon from *Forever Quest Route Planner* to **Quest Route Planner** (`Quest Route Planner.toc`), updated slash commands to `/qrp` (aliases `/qroute`, `/questroute`), and updated SavedVariables to `QuestRoutePlannerDB` / `QuestRoutePlannerCharDB`.
- **Smarter cross-zone chain deferral**: Follow-up quests that target another active zone in your route are deferred into the main task queue so they are routed cleanly without backtracking.
- **Pause Route Guide on edit**: Modifying quest selections or adding manual quests pauses the active Route Guide until you click **Start Route** again.

### Fixed
- Fixed dungeon exclusion filtering when building quest lists and routes.

## [v1.2.0] - 2026-12-20

### Added
- **WoW: Forever custom dungeons**: Added all 9 new WoW: Forever dungeons to the Dungeons dropdown with their quests and prerequisite chains: **Hall of Thanes** (13–20), **Ruins of Lordaeron** (15–22), **Excavation Site: Wetlands** (26–33), **City of Dalaran** (28–35), **The Drowned City** (35–42), **Krol'dok Stronghold** (40–47), **Alcaz Prison** (48–55), **Blackmaw Hold** (55–60), and **Shaper's Terrace** (58–60).
- **Bank-aware town prep**: Pre-trip prep now checks your bank in addition to your bags, emitting a **`Grab from Bank:`** step for quest items you already own in the bank (and subtracting banked items from Craft / AH Buy quantities).
- **Dalaran subzone location label**: Steps located in Dalaran (`Alterac Mountains`) now display as **`Alterac Mountains - Dalaran`** with coordinates.
- Added `/fqrp diag` diagnostic command for inspecting dungeon quest scanning.

### Fixed
- **Item-started & post-dungeon prerequisites**: Resolved item-started quest drops (`qo.Starts.Item`) and gated follow-ups that require uncompleted inside-dungeon quests or drops (e.g. *Krol'dok Moulding* before *Key Ingredients*, and *Twilight Mementos* before *Lingering Essence* / *Curios of Curiosity*).
- **Duplicate dungeon quest entries**: Deduplicated `preQuests` and `dungeonPickups` so a quest cannot unlock its turn-in step before pickup.
- **Exact required item & kill counts**: Unaccepted quests and follow-up chains now parse exact item/kill quantities from quest objective text (e.g. `4 Thick Leather` and `12 Iron Bars` for *Key Ingredients*) instead of defaulting to `1`, and Trade Goods (like leathers and cloths) are properly included in pre-trip AH/bank prep.
- **First-click Planner open**: Fixed the minimap button and Route Guide's "Open Quest Selector" button requiring two left-clicks on first load.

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
