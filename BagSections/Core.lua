-- Startup, saved variables, events and slash commands.

local addonName, ns = ...
local L = ns.L
local Rules = ns.Rules

ns.DEFAULTS = {
	frame = { point = "BOTTOMRIGHT", relativePoint = "BOTTOMRIGHT", x = -60, y = 100 },
	-- "semicompact" | "default" (shown as "Stacked"; saved under its old name) | "compact"
	layout = "semicompact",
	-- Where Rest sits relative to newly created sections: "bottom" puts new sections above
	-- Rest, "top" puts them below it. Existing sections keep their place.
	restPosition = "bottom",
	columns = 10,
	-- Semi-compact: space between rows of sections, and between sections side by side.
	semiRowSpacing = 4,
	semiColumnSpacing = 12,
	-- Semi-compact: sections sharing a row get widths to suit their item counts.
	semiDynamicColumns = false,
	-- Reagents, Ammo and Keyring can be moved among your sections like a section, instead of
	-- always sitting at the bottom.
	movableBuiltins = false,
	scale = 1,
	-- On by default so a newly created (still empty) section shows up straight away.
	showEmptySections = true,
	showKeyring = true,
	stackableRule = Rules.KIND_ITEMID,
	equippableRule = Rules.KIND_GUID,
	takeOverBags = true,
	-- Automatic Quest Items section, for every character on the account.
	autoQuest = true,
	-- Crafting reagents in normal bags shown in the Reagents section with the reagent bag.
	bagReagents = true,
	-- Automatic Reagents section in the bank, for every character on the account.
	bankReagents = true,
	-- Bank window: replaces Blizzard's at the banker; its own layout.
	replaceBank = true,
	bankLayout = "semicompact",
	bankColumns = 15, -- half as wide again as the bags by default
	bankScale = 1,
	-- Appearance
	outlineAlpha = 0.7, -- compact layout section outlines
	backgroundAlpha = 0.94,
	backgroundStyle = "dark", -- "dark" | "blizzard"
	blizzardBorder = true, -- Blizzard's bronze frame border around the window
	sectionTooltips = true, -- tooltips when hovering section names
	-- Holding Shift over an item shows how many each character has in bags and bank.
	tooltipCounts = true,
	-- Font sizes (Settings only, not the gear menu)
	sectionFontSize = 12, -- section names; compact layout names are 2 smaller
	moneyFontSize = 12, -- gold and tracked currencies
	slotsFontSize = 10, -- free slots (x / y)
	-- Saved section lists: name -> { sections = { { name, color, below, collapsed, auto } } }
	profiles = {},
	-- Every character's bags, bank and sections, for the alt viewer (see Alts.lua).
	characters = {},
}

function ns.NewSectionsBelowRest()
	return ns.db.restPosition == "top"
end

-- The automatic sections are account-wide settings: each character's section lists follow
-- them. Quest Items covers the bags and the bank, Reagents the bank (the bags have the
-- reagent bag).
function ns.SyncAutoSections()
	local below = ns.NewSectionsBelowRest()
	for _, db in ipairs({ ns.charDB, ns.charDB.bankSections }) do
		if db and db.autoQuest ~= ns.db.autoQuest then
			Rules.SetAutoQuest(db, ns.db.autoQuest, L.QUEST_ITEMS, below)
		end
	end
	local bank = ns.charDB.bankSections
	if bank and bank.autoReagent ~= ns.db.bankReagents then
		Rules.SetAuto(bank, Rules.AUTO_REAGENT, ns.db.bankReagents, L.REAGENTS, below)
	end
end

function ns.SetAutoQuest(enabled)
	ns.db.autoQuest = enabled and true or false
	ns.SyncAutoSections()
	ns.RequestRefresh()
end

function ns.SetBankReagents(enabled)
	ns.db.bankReagents = enabled and true or false
	ns.SyncAutoSections()
	ns.RequestRefresh()
end

function ns.Print(...)
	print("|cff33ff99" .. L.ADDON_NAME .. "|r:", ...)
end

local function ApplyDefaults(target, defaults)
	for key, value in pairs(defaults) do
		if type(value) == "table" then
			if type(target[key]) ~= "table" then
				target[key] = {}
			end
			ApplyDefaults(target[key], value)
		elseif target[key] == nil then
			target[key] = value
		end
	end
	return target
end

-- ns.RequestRefresh (Frame.lua) redraws every window that's open, batched per frame.

local FULL_REFRESH_EVENTS = {
	BAG_UPDATE_DELAYED = "items",
	BAG_CONTAINER_UPDATE = "layout",
	GET_ITEM_INFO_RECEIVED = "items",
	CURSOR_CHANGED = "items",
}

local BUTTON_REFRESH_EVENTS = {
	ITEM_LOCK_CHANGED = true,
	INVENTORY_SEARCH_UPDATE = true,
	BAG_NEW_ITEMS_UPDATED = true,
	QUEST_ACCEPTED = true,
	UNIT_QUEST_LOG_CHANGED = true,
	MERCHANT_SHOW = true,
	MERCHANT_CLOSED = true,
}

-- Bank contents are remembered on every visit (see Bank.lua).
local BANK_EVENTS = {
	BANKFRAME_OPENED = true,
	BANKFRAME_CLOSED = true,
	PLAYERBANKSLOTS_CHANGED = true,
	BANK_TABS_CHANGED = true,
	BANK_TAB_SETTINGS_UPDATED = true,
}

local events = CreateFrame("Frame")

local function OnAddonLoaded()
	local existingInstall = type(BagSectionsDB) == "table"
	BagSectionsCharDB = Rules.Upgrade(BagSectionsCharDB)
	if existingInstall and BagSectionsDB.autoQuest == nil then
		-- Quest Items used to be a per-character setting: keep what this character had.
		BagSectionsDB.autoQuest = BagSectionsCharDB.autoQuest
	end
	BagSectionsDB = ApplyDefaults(existingInstall and BagSectionsDB or {}, ns.DEFAULTS)
	ns.db = BagSectionsDB
	ns.charDB = BagSectionsCharDB
	-- The bank's sections and item rules live apart from the bags'.
	BagSectionsCharDB.bankSections = Rules.Upgrade(BagSectionsCharDB.bankSections)
	-- Sections with the same name in bags and bank share their items (see Rules.Link).
	Rules.LinkByName(BagSectionsCharDB, BagSectionsCharDB.bankSections)
	ns.SyncAutoSections()

	ns.Frame.Init()
	ns.BankFrame.Init()
	ns.AltFrame.Init()
	ns.Bank.Init()
	ns.Options.Init()
	if ns.db.takeOverBags then
		ns.Hooks.Install()
	end

	ns.Tooltip.Init()

	for event in pairs(FULL_REFRESH_EVENTS) do
		events:RegisterEvent(event)
	end
	for event in pairs(BUTTON_REFRESH_EVENTS) do
		events:RegisterEvent(event)
	end
	events:RegisterEvent("BAG_UPDATE_COOLDOWN")
	events:RegisterEvent("PLAYER_MONEY")
	events:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
	-- Hovering a bag button on the action bar glows that bag's slots, like Blizzard's bags.
	if EventRegistry then
		local owner = {}
		EventRegistry:RegisterCallback("BagSlot.OnEnter", function(_, bagSlot)
			if bagSlot and bagSlot.GetBagID then
				ns.Frame.HighlightBag(bagSlot:GetBagID())
			end
		end, owner)
		EventRegistry:RegisterCallback("BagSlot.OnLeave", function() ns.Frame.HighlightBag(nil) end, owner)
	end
	-- Ticking or unticking "Show on Backpack" in the Currency tab.
	if EventRegistry then
		EventRegistry:RegisterCallback("TokenFrame.OnTokenWatchChanged", function() ns.Frame.UpdateFooter() end, events)
	end
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	for event in pairs(BANK_EVENTS) do
		events:RegisterEvent(event)
	end
	events:RegisterEvent("PLAYER_LOGIN")
	events:RegisterEvent("PLAYER_LOGOUT")
end

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == addonName then
			events:UnregisterEvent("ADDON_LOADED")
			OnAddonLoaded()
		end
	elseif event == "PLAYER_LOGIN" then
		ns.ItemButtons.Precreate(ns.Inventory.Scan())
		ns.Alts.OnLogin()
	elseif event == "PLAYER_LOGOUT" then
		ns.Alts.Save(true)
	elseif event == "BANKFRAME_OPENED" then
		ns.Bank.OnOpened()
	elseif event == "BANKFRAME_CLOSED" then
		ns.Bank.OnClosed()
		ns.Alts.RequestSave()
	elseif BANK_EVENTS[event] then
		ns.Bank.RequestSnapshot()
		ns.BankFrame.RequestRefresh("items")
	elseif FULL_REFRESH_EVENTS[event] then
		ns.RequestRefresh(FULL_REFRESH_EVENTS[event])
		if event == "BAG_UPDATE_DELAYED" then
			ns.Bank.RequestSnapshot()
			ns.Alts.RequestSave()
		end
	elseif BUTTON_REFRESH_EVENTS[event] then
		ns.RequestRefresh("buttons")
	elseif event == "BAG_UPDATE_COOLDOWN" then
		ns.UpdateCooldowns()
	elseif event == "PLAYER_MONEY" or event == "CURRENCY_DISPLAY_UPDATE" then
		ns.Frame.UpdateFooter()
		if event == "PLAYER_MONEY" then
			ns.Alts.RequestSave()
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		ns.Sorter.OnCombatEnded()
	end
end)
events:RegisterEvent("ADDON_LOADED")

-- Finds the bag item button under the mouse, if any.
local function ItemUnderMouse()
	for _, region in ipairs(GetMouseFoci and GetMouseFoci() or {}) do
		if region.GetBagID and region.GetID and region.HasItem and region:HasItem() then
			local bag = region:GetBagID()
			if bag and ns.Inventory.IsSectionBag(bag) then
				return ns.Inventory.GetItem(bag, region:GetID())
			end
		end
	end
end

local function FindSectionByName(name)
	local lower = name:lower()
	for _, section in ipairs(ns.charDB.sections) do
		if section.name:lower() == lower then
			return section
		end
	end
end

SLASH_BAGSECTIONS1 = "/bagsections"
SLASH_BAGSECTIONS2 = "/bs"
SlashCmdList.BAGSECTIONS = function(input)
	local command, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
	command = command:lower()

	if command == "" then
		ns.Frame.Toggle()
	elseif command == "sort" then
		ns.Sorter.Sort()
	elseif command == "new" and rest ~= "" then
		Rules.CreateSection(ns.charDB, rest, ns.NewSectionsBelowRest())
		ns.RequestRefresh()
	elseif command == "add" and rest ~= "" then
		local section = FindSectionByName(rest)
		if not section then
			ns.Print(L.SECTION_NOT_FOUND:format(rest))
			return
		end
		local item = ItemUnderMouse()
		if not item then
			ns.Print(L.NO_ITEM_UNDER_MOUSE)
			return
		end
		Rules.AssignLinked(ns.charDB, ns.charDB.bankSections, item, section.id, Rules.MatchedKind(ns.charDB, item) or Rules.DefaultKind(item, ns.db))
		ns.Print(L.ADDED_TO:format(C_Item.GetItemNameByID(item.itemID) or item.itemID, section.name))
		ns.RequestRefresh()
	elseif command == "bank" then
		ns.BankFrame.Toggle()
	elseif command == "alts" and rest:lower() == "reset" then
		ns.Menu.ConfirmForgetAllAlts()
	elseif command == "alts" then
		local first = ns.Alts.GetAll()[1]
		if ns.AltFrame.IsShown() then
			ns.AltFrame.Hide()
		elseif first then
			ns.AltFrame.ShowCharacter(ns.AltFrame.GetCharacter() or first.key)
		else
			ns.Print(L.ALTS_NONE)
		end
	elseif command == "config" or command == "options" then
		ns.Options.Open()
	else
		for _, line in ipairs(L.HELP) do
			ns.Print(line)
		end
	end
end
