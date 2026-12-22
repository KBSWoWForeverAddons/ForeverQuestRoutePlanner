-- Quest Route Planner: Library Books dataset (sourced from Library Books Tracker).
local _, QRP = ...
QRP.Data = QRP.Data or {}

local MAP = {
    azeroth         = 947,
    kalimdor        = 1414,
    easternK        = 1415,
    -- Kalimdor
    azshara         = 1447,
    barrens         = 1413,
    darkshore       = 1439,
    desolace        = 1443,
    dustwallow      = 1445,
    felwood         = 1448,
    orgrimmar       = 1454,
    stonetalon      = 1442,
    tanaris         = 1446,
    thousand        = 1441,
    winterspring    = 1452,
    -- Eastern Kingdoms
    alterac         = 1416,
    arathi          = 1417,
    badlands        = 1418,
    blastedLands    = 1419,
    burningSteppes  = 1428,
    duskwood        = 1431,
    easternP        = 1423,
    elwynn          = 1429,
    ironforge       = 1455,
    lochModan       = 1432,
    searingGorge    = 1427,
    silverpine      = 1421,
    stormwind       = 1453,
    northStrangle   = 1434,
    swampOfSorrows  = 1435,
    theHinterlands  = 1425,
    tirisfal        = 1420,
    undercity       = 1458,
    westernP        = 1422,
    westfall        = 1436,
    wetlands        = 1437,
}

QRP.Data.LibraryBooks = {
    -- =========================================================================
    -- STANDARD BOOKS (29)
    -- =========================================================================
    {
        id = 79092,
        name = "Archmage Theocritus",
        aliases = { "Archmage Theocritus's Research Journal" },
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Elwynn Forest",
        mapID = MAP.elwynn,
        x = 0.6546,
        y = 0.7007,
        minLevel = 5,
        maxLevel = 10,
        dangerScore = 10,
        safeFaction = "Alliance",
        dangerNote = "Very Safe (Starter Zone)",
        tip = "Halfway up the Tower of Azora. Sparkles, nothing to fight.",
    },
    {
        id = 79095,
        name = "The Apothecary",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Tirisfal Glades",
        mapID = MAP.tirisfal,
        x = 0.5950,
        y = 0.5230,
        minLevel = 5,
        maxLevel = 10,
        dangerScore = 10,
        safeFaction = "Horde",
        enemyCity = "Alliance",
        dangerNote = "Very Safe (Horde Town)",
        tip = "On the shelf next to Apothecary Johaan in Brill's alchemy shop.",
    },
    {
        id = 79091,
        name = "Archmage Antonidas",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Ironforge",
        mapID = MAP.ironforge,
        x = 0.7597,
        y = 0.1056,
        minLevel = 1,
        maxLevel = 60,
        dangerScore = 5,
        safeFaction = "Alliance",
        enemyCity = "Horde",
        dangerNote = "Safe (Alliance Capital)",
        tip = "In the Hall of Explorers, on the centre table.",
    },
    {
        id = 79094,
        name = "The Lessons of Ta'zo",
        category = "standard",
        continent = "Kalimdor",
        zone = "Orgrimmar",
        mapID = MAP.orgrimmar,
        x = 0.3865,
        y = 0.7845,
        minLevel = 1,
        maxLevel = 60,
        dangerScore = 5,
        safeFaction = "Horde",
        enemyCity = "Alliance",
        dangerNote = "Safe (Horde Capital)",
        tip = "Large rock tablet with red writing leaning against the wall in the Valley of Spirits (left side approaching Mage trainers).",
    },
    {
        id = 79093,
        name = "Rumi of Gnomeregan",
        aliases = { "Gnomish Tome" },
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Loch Modan",
        mapID = MAP.lochModan,
        x = 0.3560,
        y = 0.4890,
        minLevel = 10,
        maxLevel = 15,
        dangerScore = 18,
        safeFaction = "Alliance",
        dangerNote = "Safe (Alliance Town)",
        tip = "The Gnomish Tome is on a table behind the Thelsamar Innkeeper.",
    },
    {
        id = 79096,
        name = "Ataeric",
        aliases = { "Arcane Secrets" },
        faction = "Horde",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Silverpine Forest",
        mapID = MAP.silverpine,
        x = 0.4340,
        y = 0.4120,
        minLevel = 10,
        maxLevel = 15,
        dangerScore = 18,
        safeFaction = "Horde",
        dangerNote = "Safe (Horde Town)",
        tip = "At The Sepulcher. Inside the tomb near Sebastian Meloche (container: \"Arcane Secrets\").",
    },
    {
        id = 79097,
        name = "Baxtan",
        aliases = { "Baxtan: On Destructive Magics", "Goblin Tome" },
        category = "standard",
        continent = "Kalimdor",
        zone = "The Barrens",
        mapID = MAP.barrens,
        x = 0.6270,
        y = 0.3630,
        minLevel = 12,
        maxLevel = 16,
        dangerScore = 20,
        dangerNote = "Very Safe (Neutral Town)",
        tip = "The Goblin Tome is right next to Gazlowe in Ratchet.",
    },
    {
        id = 78142,
        name = "Bewitchments and Glamours",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Westfall",
        mapID = MAP.westfall,
        x = 0.4540,
        y = 0.7050,
        minLevel = 14,
        maxLevel = 18,
        dangerScore = 24,
        dangerNote = "Low Risk (Moonbrook)",
        tip = "In the first hut on the left as you enter Moonbrook. Red book on the bottom of a bookshelf.",
    },
    {
        id = 78127,
        name = "The Dalaran Digest",
        aliases = { "The Dalaran Digest, Vol. 23" },
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Silverpine Forest",
        mapID = MAP.silverpine,
        x = 0.6350,
        y = 0.6310,
        minLevel = 14,
        maxLevel = 18,
        dangerScore = 25,
        dangerNote = "Low Risk (Amber Mill)",
        tip = "On a bookshelf in the main Amber Mill building (The Dalaran Digest, Vol. 23).",
    },
    {
        id = 78145,
        name = "Arcanic Systems Manual",
        category = "standard",
        continent = "Kalimdor",
        zone = "The Barrens",
        mapID = MAP.barrens,
        x = 0.5630,
        y = 0.0880,
        minLevel = 15,
        maxLevel = 19,
        dangerScore = 27,
        dangerNote = "Low Risk (Oil Rig)",
        tip = "Control room at the top of the oil rig in The Sludge Fen.",
    },
    {
        id = 78124,
        name = "Nar'thalas Almanac",
        aliases = { "Nar'thalas Almanac, Vol. 74" },
        category = "standard",
        continent = "Kalimdor",
        zone = "Darkshore",
        mapID = MAP.darkshore,
        x = 0.5961,
        y = 0.2213,
        minLevel = 15,
        maxLevel = 20,
        dangerScore = 28,
        dangerNote = "Low Risk (Ruins)",
        tip = "Go down the stairs at the Ruins of Mathystra (Nar'thalas Almanac, Vol. 74).",
    },
    {
        id = 78143,
        name = "Secrets of the Dreamers",
        category = "standard",
        continent = "Kalimdor",
        zone = "The Barrens",
        mapID = MAP.barrens,
        x = 0.4620,
        y = 0.3440,
        minLevel = 25,
        maxLevel = 28,
        dangerScore = 44,
        dangerNote = "Risky (Elite Mobs Outside WC)",
        tip = "Inside the cavern outside the Wailing Caverns entrance portal, on the opposite side. Guarded by several elite mobs; risky to solo below level 22.",
    },
    {
        id = 78148,
        name = "Runes of the Sorcerer-Kings",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Loch Modan",
        mapID = MAP.lochModan,
        x = 0.7745,
        y = 0.1416,
        minLevel = 28,
        maxLevel = 31,
        dangerScore = 48,
        dangerNote = "Risky (Elite Ogre Cave)",
        tip = "Keep to your left as you walk into Mo'grosh Stronghold (elite ogre cave). Very difficult to solo below level 25; corpse run viable at low level.",
    },
    {
        id = 78149,
        name = "Fury of the Land",
        category = "standard",
        continent = "Kalimdor",
        zone = "Stonetalon Mountains",
        mapID = MAP.stonetalon,
        x = 0.7440,
        y = 0.8570,
        minLevel = 22,
        maxLevel = 27,
        dangerScore = 38,
        dangerNote = "Moderate (Grimtotem Camp)",
        tip = "On top of a small barrel in a tent at Grimtotem Post.",
    },
    {
        id = 78147,
        name = "Crimes Against Anatomy",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Duskwood",
        mapID = MAP.duskwood,
        x = 0.1670,
        y = 0.2850,
        minLevel = 23,
        maxLevel = 28,
        dangerScore = 40,
        dangerNote = "Moderate (Crypt)",
        tip = "In the last room of the Dawning Wood Catacombs in Raven Hill Crypt (western building).",
    },
    {
        id = 78146,
        name = "Goaz Scrolls",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Wetlands",
        mapID = MAP.wetlands,
        x = 0.3363,
        y = 0.4786,
        minLevel = 24,
        maxLevel = 29,
        dangerScore = 42,
        dangerNote = "Moderate (Excavation Site)",
        tip = "Lowest level in a big urn at Whelgar's Excavation Site. Possible with corpse running as a lowbie.",
    },
    {
        id = 79947,
        name = "Geomancy",
        category = "standard",
        continent = "Kalimdor",
        zone = "Thousand Needles",
        mapID = MAP.thousand,
        x = 0.3443,
        y = 0.4015,
        extraPins = {
            { x = 0.3100, y = 0.3600, tip = "Approach path to Darkcloud Pinnacle." },
        },
        minLevel = 26,
        maxLevel = 30,
        dangerScore = 45,
        dangerNote = "Moderate (Mesa Camp)",
        tip = "On the floor inside the largest hut on Darkcloud Pinnacle mesa.",
    },
    {
        id = 79950,
        name = "Demons and You",
        aliases = { "Mysterious Book" },
        category = "standard",
        continent = "Kalimdor",
        zone = "Desolace",
        mapID = MAP.desolace,
        x = 0.5507,
        y = 0.2617,
        minLevel = 30,
        maxLevel = 35,
        dangerScore = 50,
        dangerNote = "Moderate (Fortress)",
        tip = "A Mysterious Book on a bench alongside a cauldron inside Thunder Axe Fortress.",
    },
    {
        id = 79948,
        name = "Defensive Magics 101",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Alterac Mountains",
        mapID = MAP.alterac,
        x = 0.4855,
        y = 0.5776,
        minLevel = 32,
        maxLevel = 37,
        dangerScore = 53,
        dangerNote = "Risky (Ogre Tower)",
        tip = "On a crate just inside the ogre tower at Gallows' Corner.",
    },
    {
        id = 79949,
        name = "A Web of Lies",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Arathi Highlands",
        mapID = MAP.arathi,
        x = 0.7360,
        y = 0.6520,
        minLevel = 32,
        maxLevel = 37,
        dangerScore = 54,
        dangerNote = "Moderate (Troll Village)",
        tip = "A scroll just to the right of a tent entrance at Witherbark Village.",
    },
    {
        id = 79535,
        name = "Basilisks",
        aliases = { "Research Notes" },
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Stranglethorn Vale",
        mapID = MAP.northStrangle,
        x = 0.4150,
        y = 0.5090,
        minLevel = 33,
        maxLevel = 38,
        dangerScore = 56,
        dangerNote = "Moderate (Mine Entrance)",
        tip = "The Research Notes are on a bench to the right of the Crystalvein Mine entrance.",
    },
    {
        id = 79952,
        name = "RwlRwlRwlRwl!",
        aliases = { "Waterlogged Book" },
        category = "standard",
        continent = "Kalimdor",
        zone = "Dustwallow Marsh",
        mapID = MAP.dustwallow,
        x = 0.5720,
        y = 0.2080,
        minLevel = 35,
        maxLevel = 40,
        dangerScore = 58,
        dangerNote = "Moderate (Murloc Camp)",
        tip = "The Waterlogged Book is discarded on the ground on the eastern side of the Witch Hill murloc camp.",
    },
    {
        id = 79951,
        name = "Mummies",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Badlands",
        mapID = MAP.badlands,
        x = 0.5670,
        y = 0.3990,
        extraPins = {
            { x = 0.5600, y = 0.4500, tip = "Approach via the path around here." },
        },
        minLevel = 38,
        maxLevel = 43,
        dangerScore = 62,
        dangerNote = "Risky (Crypt)",
        tip = "Approach via the path to the south. Inside the crypt.",
    },
    {
        id = 81947,
        name = "Sanguine Sorcery",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Swamp of Sorrows",
        mapID = MAP.swampOfSorrows,
        x = 0.7010,
        y = 0.5290,
        minLevel = 40,
        maxLevel = 46,
        dangerScore = 66,
        dangerNote = "Risky (Sunken Temple Exterior)",
        tip = "The uppermost walkway of the Temple, out in the open.",
    },
    {
        id = 81949,
        name = "Legends of the Tidesages",
        category = "standard",
        continent = "Kalimdor",
        zone = "Tanaris",
        mapID = MAP.tanaris,
        x = 0.7270,
        y = 0.4780,
        minLevel = 43,
        maxLevel = 48,
        dangerScore = 70,
        dangerNote = "Moderate (Pirate Cove)",
        tip = "In a bookshelf of the middle pirate building at the Pirate Cove.",
    },
    {
        id = 81954,
        name = "Venomous Journeys",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "The Hinterlands",
        mapID = MAP.theHinterlands,
        x = 0.3600,
        y = 0.7270,
        minLevel = 44,
        maxLevel = 49,
        dangerScore = 72,
        dangerNote = "Risky (High-Level Zone)",
        tip = "Behind a brown wall.",
    },
    {
        id = 81952,
        name = "Everyday Etiquette",
        category = "standard",
        continent = "Kalimdor",
        zone = "Azshara",
        mapID = MAP.azshara,
        x = 0.2075,
        y = 0.6205,
        minLevel = 45,
        maxLevel = 50,
        dangerScore = 74,
        dangerNote = "Risky (Haldarr Encampment)",
        tip = "On a crate in the Haldarr Encampment.",
    },
    {
        id = 81955,
        name = "A Mind of Metal",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Searing Gorge",
        mapID = MAP.searingGorge,
        x = 0.3790,
        y = 0.4960,
        minLevel = 46,
        maxLevel = 52,
        dangerScore = 77,
        dangerNote = "High Danger (Searing Gorge)",
        tip = "Look inside the tent, on the table.",
    },
    {
        id = 81956,
        name = "Conjurer's Codex",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Blasted Lands",
        mapID = MAP.blastedLands,
        x = 0.5530,
        y = 0.3220,
        minLevel = 48,
        maxLevel = 55,
        dangerScore = 82,
        dangerNote = "High Danger (Blasted Lands)",
        tip = "Go to this location; the book sparkles.",
    },
    {
        id = 81953,
        name = "Stonewrought Design",
        category = "standard",
        continent = "Eastern Kingdoms",
        zone = "Burning Steppes",
        mapID = MAP.burningSteppes,
        x = 0.2800,
        y = 0.2900,
        minLevel = 50,
        maxLevel = 58,
        dangerScore = 88,
        dangerNote = "Very Dangerous (Blackrock Mountain)",
        tip = "Inside Blackrock Mountain: walk up the outer ramp to the chain leading down to Lothos Riftwaker's pavilion, enter Franclorn Forgewright's altar room on his left. Book is on the slab.",
    },

    -- =========================================================================
    -- LEVEL 60 BOOKS (8)
    -- =========================================================================
    {
        id = 84397,
        name = "Northern Kalimdor",
        category = "level60",
        continent = "Kalimdor",
        zone = "Felwood",
        mapID = MAP.felwood,
        x = 0.6520,
        y = 0.3300,
        minLevel = 50,
        maxLevel = 56,
        dangerScore = 84,
        dangerNote = "High Level (Timbermaw Hold)",
        tip = "Inside Timbermaw Hold near the reputation vendor.",
    },
    {
        id = 84395,
        name = "Undead Potatoes",
        category = "level60",
        continent = "Eastern Kingdoms",
        zone = "Western Plaguelands",
        mapID = MAP.westernP,
        x = 0.3820,
        y = 0.5460,
        minLevel = 52,
        maxLevel = 56,
        dangerScore = 86,
        dangerNote = "High Danger (Plaguelands)",
        tip = "Upstairs in the farmhouse.",
    },
    {
        id = 84398,
        name = "A Study of the Light",
        category = "level60",
        continent = "Eastern Kingdoms",
        zone = "Eastern Plaguelands",
        mapID = MAP.easternP,
        x = 0.7180,
        y = 0.4830,
        minLevel = 53,
        maxLevel = 58,
        dangerScore = 85,
        dangerNote = "Safe Hub Once Reached (Light's Hope)",
        tip = "Back left corner of Light's Hope Chapel.",
    },
    {
        id = 84400,
        name = "The Knight and the Lady",
        category = "level60",
        continent = "Eastern Kingdoms",
        zone = "Eastern Plaguelands",
        mapID = MAP.easternP,
        x = 0.4530,
        y = 0.4250,
        minLevel = 54,
        maxLevel = 58,
        dangerScore = 90,
        dangerNote = "High Danger (Plaguelands)",
        tip = "In a small house by the lake.",
    },
    {
        id = 84399,
        name = "Ka-Boom!",
        category = "level60",
        continent = "Kalimdor",
        zone = "Winterspring",
        mapID = MAP.winterspring,
        x = 0.6070,
        y = 0.3770,
        minLevel = 55,
        maxLevel = 60,
        dangerScore = 87,
        dangerNote = "Neutral Town (Everlook)",
        tip = "On a shelf behind the vendor inside the Alchemy hut in Everlook.",
    },
    {
        id = 84402,
        name = "Necromancy 101",
        category = "level60",
        continent = "Eastern Kingdoms",
        zone = "Western Plaguelands",
        mapID = MAP.westernP,
        x = 0.6941,
        y = 0.7284,
        minLevel = 55,
        maxLevel = 60,
        dangerScore = 92,
        dangerNote = "High Danger (Scholomance Exterior)",
        tip = "On a table in a nook near Blood of Heroes, Scholomance Castle (not inside the instance). Corpse run viable.",
    },
    {
        id = 84401,
        name = "Scourge",
        category = "level60",
        continent = "Eastern Kingdoms",
        zone = "Eastern Plaguelands",
        mapID = MAP.easternP,
        x = 0.2600,
        y = 0.1500,
        minLevel = 56,
        maxLevel = 60,
        dangerScore = 95,
        dangerNote = "Extreme Danger (Stratholme Bridge)",
        tip = "On the table right before the bridge to Stratholme.",
    },
    {
        id = 84396,
        name = "Magma or Lava?",
        category = "level60",
        continent = "Eastern Kingdoms",
        zone = "Burning Steppes",
        mapID = MAP.burningSteppes,
        x = 0.3000,
        y = 0.2400,
        minLevel = 55,
        maxLevel = 60,
        dangerScore = 96,
        dangerNote = "Extreme Danger (Blackrock Mountain)",
        tip = "Inside Blackrock Mountain: follow the chain down to Lothos Riftwaker's pavilion, pass through Franclorn Forgewright's altar room to the cavern exit. Scroll is just inside.",
    },
}

--------------------------------------------------------------------------------
-- Library Books Status & Zone Filtering
--------------------------------------------------------------------------------
local LB = {}
QRP.LibraryBooks = LB

local function NormalizeName(str)
	if not str then return "" end
	return str:lower():gsub("[%p%c]", " "):gsub("%s+", " "):gsub("^%s*(.-)%s*$", "%1")
end

local booksByID = {}
for _, book in ipairs(QRP.Data.LibraryBooks) do
	booksByID[book.id] = book
	book._matchers = { NormalizeName(book.name) }
	if book.aliases then
		for _, alias in ipairs(book.aliases) do
			book._matchers[#book._matchers + 1] = NormalizeName(alias)
		end
	end
end

local function GetCharacterKey()
	local name = QRP.SafeCall(UnitName, "player") or "Unknown"
	local realm = QRP.SafeCall(GetRealmName) or "Realm"
	return name .. "-" .. realm
end

local function ScanBagsForBooks()
	local found = {}
	local getSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
	local getLink = C_Container and C_Container.GetContainerItemLink or GetContainerItemLink
	if not (getSlots and getLink) then return found end

	for bag = 0, 4 do
		local numSlots = QRP.SafeCall(getSlots, bag) or 0
		for slot = 1, numSlots do
			local link = QRP.SafeCall(getLink, bag, slot)
			if link then
				local itemName = link:match("%[(.-)%]")
				if itemName then
					local norm = NormalizeName(itemName)
					for _, book in ipairs(QRP.Data.LibraryBooks) do
						if not found[book.id] then
							for _, matcher in ipairs(book._matchers) do
								if norm == matcher or norm:find(matcher, 1, true) then
									found[book.id] = true
									break
								end
							end
						end
					end
				end
			end
		end
	end
	return found
end

function LB.IsBookCollectedOrTurnedIn(book, inBags, inBank)
	if not book then return true end
	if QRP.freshPreview then return false end
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, book.id) == true then
		return true
	end
	if inBags == nil then
		inBags = ScanBagsForBooks()
	end
	if inBags and inBags[book.id] then return true end
	if inBank == nil and LibraryBooksTrackerDB and LibraryBooksTrackerDB.banked then
		inBank = LibraryBooksTrackerDB.banked[GetCharacterKey()]
	end
	if inBank and inBank[book.id] then return true end
	return false
end

function LB.GetBookByID(bookID)
	if type(bookID) ~= "number" then return nil end
	local book = booksByID[bookID]
	if not (book and book.mapID) then return nil end
	local bx = (book.x or 0) * 100
	local by = (book.y or 0) * 100
	local pos = QRP.Travel and QRP.Travel.Point and QRP.Travel.Point(book.mapID, bx, by)
	if not pos then return nil end
	return {
		book = book,
		id = book.id,
		name = book.name,
		map = book.mapID,
		x = bx,
		y = by,
		pos = pos,
		zoneName = book.zone or QRP.MapName(book.mapID),
		tip = book.tip,
	}
end

function LB.MissingInZones(zoneSet)
	local out = {}
	if not zoneSet then return out end
	local side = QRP.PlayerSide()
	local playerLevel = QRP.SafeCall(UnitLevel, "player") or 60
	local inBags = ScanBagsForBooks()
	local inBank = (LibraryBooksTrackerDB and LibraryBooksTrackerDB.banked and LibraryBooksTrackerDB.banked[GetCharacterKey()]) or {}

	for _, book in ipairs(QRP.Data.LibraryBooks) do
		if book.mapID and zoneSet[book.mapID]
			and (not book.faction or book.faction == side)
			and (book.enemyCity ~= side)
			and (playerLevel >= (book.minLevel or 1) - 3)
			and not LB.IsBookCollectedOrTurnedIn(book, inBags, inBank)
		then
			local bx = (book.x or 0) * 100
			local by = (book.y or 0) * 100
			local pos = QRP.Travel.Point(book.mapID, bx, by)
			if pos then
				out[#out + 1] = {
					book = book,
					id = book.id,
					name = book.name,
					map = book.mapID,
					x = bx,
					y = by,
					pos = pos,
					zoneName = book.zone or QRP.MapName(book.mapID),
					tip = book.tip,
				}
			end
		end
	end
	return out
end
