-- Forever Quest Route Planner: Continent/zone catalog, faction Auction House
-- locations, and crafting profession hints for pre-trip quest preparation.
local _, FQRP = ...
FQRP.Data = FQRP.Data or {}

-- Questing zones grouped by continent (uiMapIDs match WorldGraph.lua / WoW: Forever).
FQRP.Data.Continents = {
	{
		key = "EK",
		name = "Eastern Kingdoms",
		zones = {
			1416, -- Alterac Mountains
			1417, -- Arathi Highlands
			1418, -- Badlands
			1419, -- Blasted Lands
			1428, -- Burning Steppes
			1430, -- Deadwind Pass
			1426, -- Dun Morogh
			1431, -- Duskwood
			1423, -- Eastern Plaguelands
			1429, -- Elwynn Forest
			1424, -- Hillsbrad Foothills
			1432, -- Loch Modan
			1433, -- Redridge Mountains
			2548, -- Riverglades
			1427, -- Searing Gorge
			1421, -- Silverpine Forest
			1434, -- Stranglethorn Vale
			1435, -- Swamp of Sorrows
			1425, -- The Hinterlands
			1420, -- Tirisfal Glades
			1422, -- Western Plaguelands
			1436, -- Westfall
			1437, -- Wetlands
		},
	},
	{
		key = "KAL",
		name = "Kalimdor",
		zones = {
			1440, -- Ashenvale
			1447, -- Azshara
			1439, -- Darkshore
			1443, -- Desolace
			1411, -- Durotar
			1445, -- Dustwallow Marsh
			1448, -- Felwood
			1444, -- Feralas
			1450, -- Moonglade
			1412, -- Mulgore
			1451, -- Silithus
			1442, -- Stonetalon Mountains
			1446, -- Tanaris
			1438, -- Teldrassil
			1413, -- The Barrens
			1441, -- Thousand Needles
			1449, -- Un'Goro Crater
			1452, -- Winterspring
		},
	},
}

-- Auction House locations for pre-trip shopping steps.
FQRP.Data.AuctionHouses = {
	{ map = 1455, x = 24.8, y = 73.5, side = "A",  name = "Ironforge Auction House" },
	{ map = 1453, x = 53.6, y = 59.8, side = "A",  name = "Stormwind Auction House" },
	{ map = 1457, x = 56.5, y = 52.0, side = "A",  name = "Darnassus Auction House" },
	{ map = 1454, x = 55.5, y = 64.0, side = "H",  name = "Orgrimmar Auction House" },
	{ map = 1458, x = 61.0, y = 56.0, side = "H",  name = "Undercity Auction House" },
	{ map = 1456, x = 40.5, y = 52.0, side = "H",  name = "Thunder Bluff Auction House" },
	{ map = 1434, x = 26.6, y = 76.5, side = "AH", name = "Booty Bay Auction House" },
}

-- Lowercase item name -> crafting profession hint.
-- Used ONLY for items that are already determined to be non-farmable in the target zones
-- (so farmable zone drops like Buzzard Wing are always excluded).
FQRP.Data.CraftableItemProfessions = {
	["frost oil"]                 = "Alchemy",
	["oil of immolation"]         = "Alchemy",
	["elixir of giant growth"]    = "Alchemy",
	["invisibility potion"]       = "Alchemy",
	["lesser invisibility potion"]= "Alchemy",
	["healing potion"]            = "Alchemy",
	["greater healing potion"]    = "Alchemy",
	["free action potion"]        = "Alchemy",
	["gyrochronatom"]             = "Engineering",
	["bronze tube"]               = "Engineering",
	["coarse blasting powder"]    = "Engineering",
	["heavy blasting powder"]     = "Engineering",
	["iron grenade"]              = "Engineering",
	["mithril casing"]            = "Engineering",
	["copper modulator"]          = "Engineering",
	["deadly blunderbuss"]        = "Engineering",
	["silver contact"]            = "Engineering",
	["patterned bronze bracers"]  = "Blacksmithing",
	["green iron bracers"]        = "Blacksmithing",
	["big iron bomb"]             = "Engineering",
	["bronze bar"]                = "Mining",
	["iron bar"]                  = "Mining",
	["silver bar"]                = "Mining",
	["steel bar"]                 = "Mining",
	["gold bar"]                  = "Mining",
	["mithril bar"]               = "Mining",
	["truesilver bar"]            = "Mining",
	["thorium bar"]               = "Mining",
	["bolt of woolen cloth"]      = "Tailoring",
	["bolt of silk cloth"]        = "Tailoring",
	["bolt of mageweave"]         = "Tailoring",
	["linen cloth"]               = "Tailoring",
	["wool cloth"]                = "Tailoring",
	["silk cloth"]                = "Tailoring",
	["mageweave cloth"]           = "Tailoring",
	["runecloth"]                 = "Tailoring",
	["light leather"]             = "Skinning",
	["medium leather"]            = "Skinning",
	["heavy leather"]             = "Skinning",
	["thick leather"]             = "Skinning",
	["rugged leather"]            = "Skinning",
	["cured medium hide"]         = "Leatherworking",
	["cured heavy hide"]          = "Leatherworking",
	["heavy armor kit"]           = "Leatherworking",
	["barbaric belt"]             = "Leatherworking",
}

-- Returns the best faction capital Auction House (never uses the neutral Booty Bay AH).
-- Priority:
--   1. The capital city the player is already in.
--   2. A faction capital the player can Hearthstone or Teleport to right now (off cooldown),
--      so you never Hearth to Stormwind only to fly to Ironforge just for the AH.
--   3. The faction capital AH closest to targetPt (or fromPt if no targetPt).
function FQRP.Data.NearestAuctionHouse(fromPt, targetPt, teleports)
	local side = FQRP.PlayerSide()
	local tag = (side == "Horde") and "H" or "A"

	local function MakeAH(ah)
		local pos = FQRP.Travel and FQRP.Travel.Point and FQRP.Travel.Point(ah.map, ah.x, ah.y)
		if not pos then return nil end
		return {
			map = ah.map,
			x = ah.x,
			y = ah.y,
			pos = pos,
			name = ah.name,
			zoneName = FQRP.MapName(ah.map),
		}
	end

	-- 1. Already inside one of your faction capital cities
	if fromPt and fromPt.map then
		for _, ah in ipairs(FQRP.Data.AuctionHouses) do
			if ah.side == tag and ah.map == fromPt.map then
				local res = MakeAH(ah)
				if res then return res end
			end
		end
	end

	-- 2. Ready Hearthstone / Astral Recall / Mage Teleport to a faction capital
	if type(teleports) == "table" then
		local bestTpAH, bestTpDist = nil, math.huge
		for _, tp in ipairs(teleports) do
			if (tp.ready or 0) <= 0 and tp.dest and tp.dest.map then
				for _, ah in ipairs(FQRP.Data.AuctionHouses) do
					if ah.side == tag and ah.map == tp.dest.map then
						local res = MakeAH(ah)
						if res then
							local d = targetPt and FQRP.Travel.Time(res.pos, targetPt) or 0
							if d < bestTpDist then
								bestTpDist = d
								bestTpAH = res
							end
						end
					end
				end
			end
		end
		if bestTpAH then return bestTpAH end
	end

	-- 3. Faction capital AH closest to the destination (targetPt), falling back to fromPt
	local refPt = targetPt or fromPt
	local best, bestT = nil, math.huge
	for _, ah in ipairs(FQRP.Data.AuctionHouses) do
		if ah.side == tag then
			local res = MakeAH(ah)
			if res then
				local t = refPt and FQRP.Travel.Time(res.pos, refPt) or 0
				if t < bestT then
					bestT = t
					best = res
				end
			end
		end
	end
	return best
end

-- Classic/Forever dungeon catalog (areaId/areaIds match QuestieDB zoneOrSort).
-- Multi-wing dungeons (Dire Maul, Stratholme) use unique keys and include/exclude
-- keyword lists so each wing shows its own quests plus shared/overlapping ones.
FQRP.Data.Dungeons = {
	{ key = "2437",   areaId = 2437, name = "Ragefire Chasm",        minLevel = 13, maxLevel = 18, side = "H"  },
	{
		key = "16919", areaId = 16919, name = "Hall of Thanes", minLevel = 13, maxLevel = 20, side = "AH",
		questIds = { 98423 },
	},
	{
		key = "16611", areaId = 16611, areaIds = { 16611, 153 }, name = "Ruins of Lordaeron", minLevel = 15, maxLevel = 22, side = "AH",
	},
	{ key = "718",    areaId = 718,  name = "Wailing Caverns",       minLevel = 17, maxLevel = 24, side = "AH" },
	{ key = "1581",   areaId = 1581, name = "The Deadmines",         minLevel = 17, maxLevel = 26, side = "AH" },
	{ key = "209",    areaId = 209,  name = "Shadowfang Keep",       minLevel = 22, maxLevel = 30, side = "AH" },
	{ key = "719",    areaId = 719,  name = "Blackfathom Deeps",     minLevel = 24, maxLevel = 32, side = "AH" },
	{ key = "717",    areaId = 717,  name = "The Stockade",          minLevel = 24, maxLevel = 32, side = "A"  },
	{ key = "16732",  areaId = 16732, name = "Excavation Site: Wetlands", minLevel = 26, maxLevel = 33, side = "AH" },
	{
		key = "16544", areaId = 16544, name = "City of Dalaran", minLevel = 28, maxLevel = 35, side = "AH",
		excludeQuestIds = { [96602] = true, [96603] = true, [96609] = true, [96812] = true },
	},
	{ key = "721",    areaId = 721,  areaIds = { 721, 133 }, name = "Gnomeregan", minLevel = 29, maxLevel = 38, side = "AH" },
	{
		key = "491", areaId = 491, areaIds = { 491, 1717 }, name = "Razorfen Kraul", minLevel = 29, maxLevel = 38, side = "AH",
		questIds = { 1101, 1102, 1109, 1142, 1144, 1221, 6522 },
	},
	{ key = "796",    areaId = 796,  name = "Scarlet Monastery",     minLevel = 32, maxLevel = 44, side = "AH" },
	{
		key = "16550", areaId = 16550, name = "The Drowned City", minLevel = 35, maxLevel = 42, side = "AH",
		questIds = { 95798, 95799, 96078 },
	},
	{ key = "722",    areaId = 722,  name = "Razorfen Downs",        minLevel = 37, maxLevel = 46, side = "AH" },
	{ key = "16842",  areaId = 16842, name = "Krol'dok Stronghold",  minLevel = 40, maxLevel = 47, side = "AH" },
	{ key = "1337",   areaId = 1337, areaIds = { 1337, 1517 }, name = "Uldaman", minLevel = 41, maxLevel = 51, side = "AH" },
	{ key = "1176",   areaId = 1176, name = "Zul'Farrak",            minLevel = 44, maxLevel = 54, side = "AH" },
	{ key = "2100",   areaId = 2100, name = "Maraudon",              minLevel = 46, maxLevel = 55, side = "AH" },
	{ key = "16620",  areaId = 16620, name = "Alcaz Prison",         minLevel = 48, maxLevel = 55, side = "AH" },
	{ key = "1417",   areaId = 1417, areaIds = { 1417, 1477 }, name = "Sunken Temple", minLevel = 50, maxLevel = 56, side = "AH" },
	{ key = "1584",   areaId = 1584, name = "Blackrock Depths",      minLevel = 52, maxLevel = 60, side = "AH" },
	{ key = "16554",  areaId = 16554, name = "Blackmaw Hold",        minLevel = 55, maxLevel = 60, side = "AH" },
	{ key = "1583",   areaId = 1583, name = "Lower Blackrock Spire", minLevel = 55, maxLevel = 60, side = "AH" },
	{
		key = "2557_E", areaId = 2557, name = "Dire Maul: East", minLevel = 55, maxLevel = 60, side = "AH",
		wingKeywords = { "pusillin", "lethtendris", "alzzin", "reliquary", "felvine", "elven legends", "arcane refreshment", "a hasty retreat" },
		excludeKeywords = { "gordok", "ogre suit", "tribute", "madness within", "shen'dralar", "immol'thar", "tortheldrin", "fengus", "slip'kik", "moldar", "kromcrush", "shackle" },
	},
	{
		key = "2557_W", areaId = 2557, name = "Dire Maul: West", minLevel = 56, maxLevel = 60, side = "AH",
		wingKeywords = { "madness within", "shen'dralar", "elven legends", "immol'thar", "tortheldrin", "tendris", "libram", "arcana", "prince" },
		excludeKeywords = { "pusillin", "lethtendris", "alzzin", "felvine", "gordok", "ogre suit", "tribute", "fengus", "slip'kik", "moldar", "kromcrush" },
	},
	{
		key = "2557_N", areaId = 2557, name = "Dire Maul: North", minLevel = 56, maxLevel = 60, side = "AH",
		wingKeywords = { "gordok", "ogre suit", "tribute", "fengus", "slip'kik", "moldar", "kromcrush", "elven legends", "unfinished", "king" },
		excludeKeywords = { "pusillin", "lethtendris", "alzzin", "felvine", "madness within", "shen'dralar", "immol'thar", "tortheldrin" },
	},
	{
		key = "2017_L", areaId = 2017, name = "Stratholme: Live", minLevel = 58, maxLevel = 60, side = "AH",
		wingKeywords = { "houses of the holy", "truth", "canon", "timmy", "balnazzar", "dathrohan", "scarlet", "love and family", "archivist", "medallion of faith", "siabi", "fras", "active agent", "above and beyond", "in dreams" },
		excludeKeywords = { "baron", "rivendare", "ramstein", "nerub", "maleki", "magistrate", "auroth", "flesh does not lie", "dead man's plea", "scholomance" },
	},
	{
		key = "2017_U", areaId = 2017, name = "Stratholme: Undead", minLevel = 58, maxLevel = 60, side = "AH",
		wingKeywords = { "baron", "rivendare", "ramstein", "nerub", "maleki", "magistrate", "auroth", "flesh does not lie", "dead man's plea", "restless souls", "active agent", "above and beyond" },
		excludeKeywords = { "houses of the holy", "canon", "timmy", "balnazzar", "dathrohan", "scarlet", "love and family", "archivist", "medallion of faith", "siabi", "fras", "scholomance" },
	},
	{ key = "16667",  areaId = 16667, name = "Shaper's Terrace",     minLevel = 58, maxLevel = 60, side = "AH" },
	{ key = "2057",   areaId = 2057, name = "Scholomance",           minLevel = 58, maxLevel = 60, side = "AH" },
}

-- Tier 0.5 (Dungeon Set 2) quest IDs and unique lowercase title keywords to exclude.
FQRP.Data.Tier05QuestIds = {
	[8905] = true, [8906] = true, [8907] = true, [8908] = true, [8909] = true, [8910] = true, [8911] = true, [8912] = true,
	[8913] = true, [8914] = true, [8915] = true, [8916] = true, [8917] = true, [8918] = true, [8919] = true, [8920] = true,
	[8921] = true, [8922] = true, [8923] = true, [8924] = true, [8925] = true, [8926] = true, [8927] = true, [8928] = true,
	[8929] = true, [8930] = true, [8945] = true, [8946] = true, [8947] = true, [8948] = true, [8949] = true, [8950] = true,
	[8951] = true, [8952] = true, [8953] = true, [8954] = true, [8955] = true, [8956] = true, [8957] = true, [8958] = true,
	[8959] = true, [8960] = true, [8961] = true, [8962] = true, [8963] = true, [8964] = true, [8965] = true, [8966] = true,
	[8967] = true, [8968] = true, [8969] = true, [8970] = true, [8977] = true, [8978] = true, [8985] = true, [8986] = true,
	[8987] = true, [8988] = true, [8989] = true, [8990] = true, [8991] = true, [8992] = true, [8994] = true, [8995] = true,
	[8996] = true, [8997] = true, [8998] = true, [8999] = true, [9000] = true, [9001] = true, [9002] = true, [9003] = true,
	[9004] = true, [9005] = true, [9006] = true, [9007] = true, [9008] = true, [9009] = true, [9010] = true, [9011] = true,
	[9012] = true, [9013] = true, [9014] = true, [9015] = true, [9016] = true, [9017] = true, [9018] = true, [9019] = true,
	[9020] = true, [9021] = true, [9022] = true, [9023] = true, [9024] = true, [9025] = true, [9026] = true, [9027] = true,
	[9028] = true, [9029] = true, [9030] = true, [9031] = true, [9032] = true,
}

-- Optional quests excluded from default zone plans unless "Include optional/long chains" is enabled
-- (e.g. slow underwater farming or expensive AH-only quests).
FQRP.Data.OptionalQuestIds = {
	[705] = true, -- Pearl Diving (9 Blue Pearls)
}

FQRP.Data.Tier05Keywords = {
	"an earnest proposition",
	"supernatural device",
	"ectoplasmic distiller",
	"hunting for ectoplasm",
	"portable power source",
	"a shifty merchant",
	"return to deliana",
	"return to mokvar",
	"in search of anthion",
	"anthion's",
	"falrin's vendetta",
	"bodley's unfortunate fate",
	"three kings of flame",
	"components of importance",
	"lord valthalak",
	"alcaz island in your future",
	"saving the best for last",
	"back to the beginning",
	"dead man's plea",
	"evidence of the",
	"proof of life",
}

-- Very long pre-quest chains (e.g. Tirion Fordring / "In Dreams") shown as [Optional]
-- in dungeon plans instead of dumping hours of required solo objectives into the route.
FQRP.Data.OptionalPreQuestIds = {
	[5542] = true, -- Demon Dogs
	[5543] = true, -- Blood Tinged Skies
	[5544] = true, -- Carrion Grubbage
	[5742] = true, -- Redemption
	[5781] = true, -- Of Forgotten Memories
	[5845] = true, -- Of Lost Honor
	[5846] = true, -- Of Love and Family (part 1)
	[5848] = true, -- Of Love and Family (part 2)
	[5861] = true, -- Find Myranda
	[5862] = true, -- Scarlet Subterfuge
	[5944] = true, -- In Dreams
}

FQRP.Data.OptionalPreQuestKeywords = {
	"demon dogs",
	"blood tinged skies",
	"carrion grubbage",
	"of forgotten memories",
	"of lost honor",
	"of love and family",
	"find myranda",
	"scarlet subterfuge",
	"in dreams",
}

-- Returns all dungeons sorted by minimum level (faction-only dungeons are tagged in the UI).
function FQRP.Data.GetDungeons()
	return FQRP.Data.Dungeons
end

function FQRP.Data.GetDungeonByAreaId(keyOrAreaId)
	if not keyOrAreaId then return nil end
	for _, d in ipairs(FQRP.Data.Dungeons) do
		if d.key == keyOrAreaId or d.areaId == keyOrAreaId then return d end
	end
	return nil
end

local dungeonAreaSet, dungeonQuestSet, dungeonExcludeSet, dungeonNameSet

function FQRP.Data.IsDungeonQuest(questID, zoneOrSort, header)
	if not dungeonAreaSet then
		dungeonAreaSet = {}
		dungeonQuestSet = {}
		dungeonExcludeSet = {}
		dungeonNameSet = {}
		for _, d in ipairs(FQRP.Data.Dungeons) do
			if type(d.areaId) == "number" then dungeonAreaSet[d.areaId] = true end
			if type(d.areaIds) == "table" then
				for _, id in ipairs(d.areaIds) do
					if type(id) == "number" then dungeonAreaSet[id] = true end
				end
			end
			if type(d.questIds) == "table" then
				for _, qid in ipairs(d.questIds) do
					dungeonQuestSet[qid] = true
				end
			end
			if type(d.excludeQuestIds) == "table" then
				for qid in pairs(d.excludeQuestIds) do
					dungeonExcludeSet[qid] = true
				end
			end
			if type(d.name) == "string" and d.name ~= "" then
				local base = d.name:match("^([^:]+)") or d.name
				dungeonNameSet[base:lower()] = true
			end
		end
	end
	if questID and dungeonExcludeSet[questID] then return false end
	if questID and dungeonQuestSet[questID] then return true end
	if type(zoneOrSort) == "number" and dungeonAreaSet[zoneOrSort] then return true end
	if type(header) == "string" and header ~= "" and dungeonNameSet[header:lower()] then return true end
	return false
end

-- Returns a sorted list of continents with localized zone names.
function FQRP.Data.GetContinentZones()
	local result = {}
	for _, cont in ipairs(FQRP.Data.Continents) do
		local zList = {}
		for _, mapID in ipairs(cont.zones) do
			local zName = FQRP.MapName(mapID)
			if zName and not zName:match("^Zone %d+$") then
				zList[#zList + 1] = { mapID = mapID, name = zName }
			end
		end
		table.sort(zList, function(a, b) return a.name < b.name end)
		result[#result + 1] = {
			key = cont.key,
			name = cont.name,
			zones = zList,
		}
	end
	return result
end
