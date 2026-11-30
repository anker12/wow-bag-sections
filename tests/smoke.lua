-- Loads the whole addon against a minimal mock of the WoW API and drives the main flows
-- (open bags, render, drag an item into a section, sort, slash commands).
-- It catches Lua errors and wrong globals; it can't check how anything looks in game.
-- Run from the repo root: lua tests/smoke.lua

local realPrint = print

-- Mock frames: any unknown method is a no-op returning nil.
local frames = {}
-- Templates that exist in WoW: Forever (checked against Blizzard's Forever UI source).
-- CreateFrame fails in game for any other, so it fails here too.
local KNOWN_TEMPLATES = {
	BackdropTemplate = true, BagSearchBoxTemplate = true, ContainerFrameItemButtonTemplate = true,
	FlatPanelBackgroundTemplate = true, NineSlicePanelTemplate = true, UIPanelCloseButton = true,
	UIPanelButtonTemplate = true, BankPanelPurchaseButtonScriptTemplate = true,
}
local function NewFrame(frameType, name, parent, template)
	for t in tostring(template or ""):gmatch("[^,%s]+") do
		if not KNOWN_TEMPLATES[t] then error("CreateFrame(): Couldn't find inherited node '" .. t .. "'", 2) end
	end
	local frame = { _type = frameType, _name = name, _parent = parent, _template = template, _shown = true, _scripts = {}, _attrs = {}, _level = 1 }
	if frameType == "Frame" and parent == nil then frame._shown = true end
	local methods = {
		GetName = function(self) return self._name end,
		-- Like WoW: OnShow/OnHide only fire when visibility changes, and a frame is only
		-- visible if its parents are.
		Show = function(self)
			local was = self:IsVisible()
			self._shown = true
			if not was and self:IsVisible() and self._scripts.OnShow then self._scripts.OnShow(self) end
			for _, hook in ipairs(rawget(self, "_methodHooks") and self._methodHooks.Show or {}) do hook(self) end
		end,
		Hide = function(self)
			local was = self:IsVisible()
			self._shown = false
			if was and self._scripts.OnHide then self._scripts.OnHide(self) end
			for _, hook in ipairs(rawget(self, "_methodHooks") and self._methodHooks.Hide or {}) do hook(self) end
		end,
		SetShown = function(self, shown) if shown then self:Show() else self:Hide() end end,
		IsShown = function(self) return self._shown end,
		IsVisible = function(self)
			if not self._shown then return false end
			local up = rawget(self, "_parent")
			if up and type(up) == "table" and up.IsVisible then return up:IsVisible() end
			return true
		end,
		SetScript = function(self, script, fn) self._scripts[script] = fn end,
		GetScript = function(self, script) return self._scripts[script] end,
		HookScript = function(self, script, fn) local old = self._scripts[script]; self._scripts[script] = function(...) if old then old(...) end fn(...) end end,
		GetFrameLevel = function(self) return self._level end,
		SetPoint = function(self, point, rel, relPoint, x, y) self._point = { point, rel, relPoint, x, y } end,
		SetSize = function(self, w, h) self._w, self._h = w, h end,
		SetWidth = function(self, w) self._w = w end,
		SetHeight = function(self, h) self._h = h end,
		GetWidth = function(self) return self._w end,
		GetHeight = function(self) return self._h end,
		-- Roughly 6 pixels per character, so text has a width to lay out.
		GetStringWidth = function(self) return #(self._text or "") * 6 end,
		SetFontObject = function(self, font) self._font = font end,
		SetFrameStrata = function(self, strata) self._strata = strata end,
		GetLeft = function() return 0 end,
		GetTop = function() return 0 end,
		GetEffectiveScale = function() return 1 end,
		ClearAllPoints = function(self) self._point = nil end,
		SetFrameLevel = function(self, level) self._level = level end,
		GetPoint = function() return "BOTTOMRIGHT", nil, "BOTTOMRIGHT", -60, 100 end,
		CreateFontString = function() return NewFrame("FontString") end,
		-- Texture templates are checked like frame templates (none are in use).
		CreateTexture = function(_, _, _, template) return NewFrame("Texture", nil, nil, template) end,
		CreateMaskTexture = function() return NewFrame("MaskTexture") end,
		GetHighlightTexture = function(self) self._hl = self._hl or NewFrame("Texture"); return self._hl end,
		GetNormalTexture = function(self) self._normal = self._normal or NewFrame("Texture"); return self._normal end,
		SetText = function(self, text) self._text = text end,
		GetText = function(self) return self._text end,
		SetAttribute = function(self, key, value) self._attrs[key] = value; if self.OnAttributeChanged then self:OnAttributeChanged(key, value) end end,
		SetID = function(self, id) self._id = id end,
		GetID = function(self) return self._id or 0 end,
		GetParent = function(self) return self._parent end,
		SetParent = function(self, newParent) self._parent = newParent end,
		RegisterEvent = function(self, event) self._events = self._events or {}; self._events[event] = true end,
	}
	setmetatable(frame, { __index = function(_, key)
		-- Widget methods are capitalised; anything else is a plain field that is just unset.
		if methods[key] then return methods[key] end
		if type(key) == "string" and key:match("^%u") then return function() end end
	end })
	if template == "ContainerFrameItemButtonTemplate" then
		-- The bits of ContainerFrameItemButtonMixin the addon calls.
		frame.OnAttributeChanged = function(self, key, value) if key == "bagid" then self.bagID = value end end
		frame.SetBagID = function(self, bag) self:SetAttribute("bagid", bag) end
		-- Like Blizzard's mixin: the button's own bag if set, otherwise its parent's ID.
		frame.GetBagID = function(self) return self.bagID or self._parent:GetID() end
		frame.SetHasItem = function(self, has) self.hasItem = has and 1 or nil end
		frame.HasItem = function(self) return self.hasItem end
		frame.BagIndicator = NewFrame("Texture")
		frame.BagIndicator._shown = false
		frame._shown = false
	end
	table.insert(frames, frame)
	return frame
end

-- Mock inventory: backpack with 16 slots, bag 1 with 4 slots, reagent bag with 2.
local ITEMS = {
	["0:1"] = { itemID = 6948, name = "Hearthstone", stack = 1 },
	["0:2"] = { itemID = 2901, name = "Mining Pick", stack = 1 },
	["0:3"] = { itemID = 100, name = "Sword", stack = 1, equip = true },
	["0:5"] = { itemID = 200, name = "Potion", stack = 5, maxStack = 20 },
	["1:2"] = { itemID = 300, name = "Campfire Kit", stack = 1 },
	["5:1"] = { itemID = 400, name = "Herb", stack = 10, maxStack = 200 },
	["1:3"] = { itemID = 600, name = "Bloody Tooth", stack = 1, quest = true },
	["0:7"] = { itemID = 500, name = "Linen Cloth", stack = 8, maxStack = 200, reagent = true },
}
local NUM_SLOTS = { [0] = 16, [1] = 4, [2] = 0, [3] = 0, [4] = 0, [5] = 2, [-1] = 0 }
-- Bank: one character bank tab (bag 6, 4 slots) and one account bank tab (bag 15, 2 slots).
NUM_SLOTS[6], NUM_SLOTS[15] = 4, 2
ITEMS["6:2"] = { itemID = 700, name = "Old Robe", stack = 1 }
ITEMS["15:1"] = { itemID = 800, name = "Shared Ore", stack = 12, maxStack = 20 }
-- The bag in the bank's bag slot 2 (Characterbanktab is the bank's list of bag slots).
ITEMS["-2:2"] = { itemID = 900, name = "Bank Bag", stack = 1 }
-- Bag family per bag (Blizzard's item family bits): 1 is a quiver, 2 an ammo pouch.
local BAG_FAMILY = {}
local cursor -- { bag, slot }
local sortCalls = 0

local function ItemAt(bag, slot) return ITEMS[bag .. ":" .. slot] end

local function MakeLocation(bag, slot)
	return {
		bag = bag, slot = slot,
		IsValid = function() return true end,
		IsBagAndSlot = function() return true end,
		GetBagAndSlot = function(self) return self.bag, self.slot end,
	}
end

_G.Enum = {
	BankType = { Character = 0, Guild = 1, Account = 2 },
	BagIndex = { Characterbanktab = -2, Keyring = -1, Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5, CharacterBankTab_1 = 6, CharacterBankTab_9 = 14 },
	TooltipDataType = { Item = 0 },
	ItemClass = { Questitem = 12 },
}
_G.Constants = { InventoryConstants = { NumBagSlots = 4 } }
_G.C_Container = {
	GetContainerNumSlots = function(bag) return NUM_SLOTS[bag] or 0 end,
	GetContainerItemID = function(bag, slot) local i = ItemAt(bag, slot); return i and i.itemID end,
	GetContainerItemInfo = function(bag, slot)
		local i = ItemAt(bag, slot)
		if not i then return nil end
		return { iconFileID = 1, stackCount = i.stack, isLocked = false, quality = 1, isReadable = false, hyperlink = "link", isFiltered = false, hasNoValue = false, itemID = i.itemID, isBound = false }
	end,
	GetContainerItemQuestInfo = function(bag, slot) local i = ItemAt(bag, slot); return { isQuestItem = i and i.quest or false } end,
	GetContainerNumFreeSlots = function(bag)
		local free = 0
		for slot = 1, NUM_SLOTS[bag] or 0 do if not ItemAt(bag, slot) then free = free + 1 end end
		return free, BAG_FAMILY[bag] or 0
	end,
	GetContainerFreeSlots = function(bag)
		local list = {}
		for slot = 1, NUM_SLOTS[bag] or 0 do if not ItemAt(bag, slot) then table.insert(list, slot) end end
		return list
	end,
	HasContainerItem = function(bag, slot) return ItemAt(bag, slot) ~= nil end,
	PickupContainerItem = function(bag, slot)
		if cursor then
			ITEMS[bag .. ":" .. slot], ITEMS[cursor.bag .. ":" .. cursor.slot] = ITEMS[cursor.bag .. ":" .. cursor.slot], ITEMS[bag .. ":" .. slot]
			cursor = nil
		elseif ItemAt(bag, slot) then
			cursor = { bag = bag, slot = slot }
		end
	end,
	SortBags = function() sortCalls = sortCalls + 1 end,
	SortBank = function(bankType) _G._bankSorted = bankType end,
	GetSortBagsRightToLeft = function() return false end,
	SetSortBagsRightToLeft = function() end,
}
-- _G._staleCursor mimics GetCursorItem still answering after the cursor was emptied.
_G.C_Cursor = { GetCursorItem = function()
	if _G._badCursorLocation then return _G._badCursorLocation end
	local c = cursor or _G._staleCursor
	return c and MakeLocation(c.bag, c.slot) or nil
end }
_G.C_Item = {
	DoesItemExist = function(loc) return ItemAt(loc.bag, loc.slot) ~= nil end,
	GetItemIcon = function(loc) local i = ItemAt(loc.bag, loc.slot); return i and 1 end,
	GetItemLink = function(loc) local i = ItemAt(loc.bag, loc.slot); return i and ("link:" .. i.name) end,
	GetItemGUID = function(loc) return "Item-" .. loc.bag .. "-" .. loc.slot .. "-" .. ItemAt(loc.bag, loc.slot).itemID end,
	GetItemID = function(loc) local i = ItemAt(loc.bag, loc.slot); return i and i.itemID end,
	IsEquippableItem = function(itemID) for _, i in pairs(ITEMS) do if i.itemID == itemID then return i.equip or false end end return false end,
	GetItemMaxStackSizeByID = function(itemID) for _, i in pairs(ITEMS) do if i.itemID == itemID then return i.maxStack or 1 end end end,
	GetItemFamily = function() return 0 end,
	GetItemInfoInstant = function(itemID) return itemID, "", "", "", 1, itemID == 600 and 12 or 0 end,
	-- Only the 17th value (isCraftingReagent) is used.
	GetItemInfo = function(itemID)
		for _, i in pairs(ITEMS) do
			if i.itemID == itemID then
				return i.name, "link", 1, 1, 1, "", "", i.maxStack or 1, "", 1, 0, 0, 0, 0, 0, nil, i.reagent or false
			end
		end
	end,
	GetItemNameByID = function(itemID) for _, i in pairs(ITEMS) do if i.itemID == itemID then return i.name end end end,
}
_G.C_Timer = { After = function(_, fn) fn() end }
_G._atBank = false
_G.C_Bank = {
	CanViewBank = function() return _G._atBank end,
	CloseBankFrame = function() _G._bankClosed = true end,
	CanPurchaseBankTab = function() return true end,
	FetchNextPurchasableBankTabData = function() return { tabCost = 100000, canAfford = _G._canAfford ~= false } end,
	-- Slot 1 is the bank; slot 2 is bought (the bag below), slots 3-4 aren't.
	FetchMaxNumBankTabs = function() return 4 end,
	PurchaseBankTab = function() end,
	FetchPurchasedBankTabData = function(bankType)
		if bankType == 0 then return { { ID = 6, name = "Gear", icon = 1 }, { ID = 7, name = "", icon = 2 } } end
		if bankType == 2 then return { { ID = 15, name = "", icon = 1 } } end
		return {}
	end,
}
_G.time = os.time
_G.HandleModifiedItemClick = function(link) _G._linked = link end
_G.C_ActionBar = { ShouldShowKeyring = function() return false end }
_G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return MakeLocation(bag, slot) end }
_G.CreateFrame = NewFrame
_G.UIParent = NewFrame("Frame", "UIParent")
-- Blizzard's Settings panel; _G._settingsPage is the category it's showing.
_G.SettingsPanel = NewFrame("Frame", "SettingsPanel", _G.UIParent)
_G.SettingsPanel._shown = false
_G.SettingsPanel.GetCurrentCategory = function() return _G._settingsPage end
_G.GameTooltip = NewFrame("GameTooltip", "GameTooltip")
_G.UIErrorsFrame = NewFrame("Frame")
_G.RED_FONT_COLOR = { GetRGBA = function() return 1, 0, 0, 1 end }
_G.SOUNDKIT = {}
_G.UISpecialFrames = {}
_G.StaticPopupDialogs = {}
_G.SlashCmdList = {}
for _, name in ipairs({ "GameTooltip_Hide", "GameTooltip_SetTitle", "GameTooltip_AddNormalLine", "GameTooltip_AddInstructionLine",
	"ClearItemButtonOverlay", "SetItemButtonQuality", "SetItemButtonCount", "SetItemButtonDesaturated", "PlaySound",
	"StaticPopup_StandardEditBoxOnEscapePressed", "ContainerFrame_AllowedToOpenBags" }) do
	_G[name] = function() return true end
end
_G.StaticPopup_Show = function(which, _, _, data) _G._lastPopup = { which = which, data = data } end
_G.ClearCursor = function() cursor = nil end
_G.CursorHasItem = function() return cursor ~= nil end
_G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
_G.NineSliceUtil = { ApplyLayoutByName = function(frame, name) frame._layout = name end }
_G.OKAY = "Okay"
_G.GetCursorInfo = function() if cursor then return "item" end end
_G.InCombatLockdown = function() return _G._inCombat end
_G.IsAltKeyDown = function() return false end
_G._shiftDown = false
_G.IsShiftKeyDown = function() return _G._shiftDown end
_G.GetMoney = function() return 12345 end
_G._playerName = "Toby"
_G.UnitName = function() return _G._playerName end
_G.UnitClass = function() return "Warrior", "WARRIOR" end
_G.GetRealmName = function() return "Hardcore" end
_G.RAID_CLASS_COLORS = { WARRIOR = { colorStr = "ffc79c6e" } }
_G.PixelUtil = {
	SetPoint = function(region, ...) region:SetPoint(...) end,
	SetSize = function(region, w, h) region:SetSize(w, h) end,
	SetHeight = function(region, h, minPixels) region:SetHeight(h); region._minPixels = minPixels end,
}
_G._now = 100
_G.GetTime = function() return _G._now end
_G._cursorX, _G._cursorY = 0, 0
_G.GetCursorPosition = function() return _G._cursorX, _G._cursorY end
_G.GetMoneyString = function(m) return tostring(m) end
-- Fonts: Blizzard's font objects and our own copies of them.
local function NewFont(size)
	local font = { _size = size }
	function font:GetFont() return "Fonts\\FRIZQT__.TTF", self._size, "" end
	function font:SetFont(_, newSize) self._size = newSize end
	function font:CopyFontObject(base) self._size = _G[base]._size end
	return font
end
_G.GameFontNormal, _G.GameFontNormalSmall = NewFont(12), NewFont(10)
_G.GameFontHighlight, _G.GameFontHighlightSmall = NewFont(12), NewFont(10)
_G.CreateFont = function(name) local font = NewFont(12); _G[name] = font; return font end
-- Currencies ticked "Show on Backpack". Change _G._currencies to change what is tracked.
_G._currencies = {}
_G.C_CurrencyInfo = { GetBackpackCurrencyInfo = function(index)
	local c = _G._currencies[index]
	return c and { name = c.name, quantity = c.quantity, iconFileID = 1, currencyTypesID = index } or nil
end }
_G.BreakUpLargeNumbers = function(n) return tostring(n) end
_G.AbbreviateNumbers = function(n) return math.floor(n / 1000) .. "K" end
_G.EventRegistry = { RegisterCallback = function(_, event, fn) _G._registryCallbacks = _G._registryCallbacks or {}; _G._registryCallbacks[event] = fn end }
_G.GetMouseFoci = function() return {} end
_G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
_G.tinsert = table.insert
_G.bit = { band = function(a, b)
	local result, bitValue = 0, 1
	while a > 0 and b > 0 do
		if a % 2 == 1 and b % 2 == 1 then result = result + bitValue end
		a, b, bitValue = math.floor(a / 2), math.floor(b / 2), bitValue * 2
	end
	return result
end }
_G.ACCEPT, _G.CANCEL, _G.YES, _G.NO = "Accept", "Cancel", "Yes", "No"
_G.NORMAL_FONT_COLOR = { GetRGB = function() return 1, 0.82, 0 end }
_G.ColorPickerFrame = {
	SetupColorPickerAndShow = function(self, info) self.info = info end,
	GetColorRGB = function() return 0.1, 0.2, 0.3 end,
}
_G.MinimalSliderWithSteppersMixin = { Label = { Right = 2 } }
-- Records the text of every menu entry in _G._menuEntries.
_G.MenuUtil = { CreateContextMenu = function(owner, fn)
	_G._menuEntries = {}
	local function Description()
		local d = {}
		setmetatable(d, { __index = function()
			return function(_, text)
				if type(text) == "string" then _G._menuEntries[text] = true end
				return Description()
			end
		end })
		return d
	end
	fn(owner, Description())
end }
_G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) _G._tooltipPostCall = fn end }
local function MockSetting() return { SetValueChangedCallback = function() end } end
_G.Settings = {
	VarType = { Boolean = "boolean", Number = "number" },
	RegisterVerticalLayoutCategory = function()
		_G._bsCategory = { GetID = function() return 1 end }
		return _G._bsCategory, { AddInitializer = function(_, init) _G._settingsButtons = _G._settingsButtons or {}; table.insert(_G._settingsButtons, init) end } end,
	RegisterAddOnSetting = MockSetting,
	RegisterProxySetting = MockSetting,
	CreateSliderOptions = function() return { SetLabelFormatter = function() end } end,
	CreateSlider = function() end,
	CreateCheckbox = function() end,
	CreateDropdown = function(_, _, optionsFn) optionsFn() end,
	CreateControlTextContainer = function() return { Add = function() end, GetData = function() return {} end } end,
	RegisterAddOnCategory = function() end,
	OpenToCategory = function() end,
}
_G.CreateSettingsListSectionHeaderInitializer = function() return {} end
_G.CreateSettingsButtonInitializer = function(_, _, onClick, _, addSearchTags)
	_G._settingsButtonSearchTags = addSearchTags
	return { onClick = onClick }
end
-- hooksecurefunc(frame, "Method", fn) adds a post-hook to that frame's method;
-- hooksecurefunc("Global", fn) wraps the global function.
_G.hooksecurefunc = function(a, b, c)
	if type(a) == "table" then
		a._methodHooks = a._methodHooks or {}
		a._methodHooks[b] = a._methodHooks[b] or {}
		table.insert(a._methodHooks[b], c)
	elseif type(_G[a]) == "function" then
		local original = _G[a]
		_G[a] = function(...) original(...) b(...) end
	end
end
-- Blizzard's bank window and the UI panel functions that show it.
_G.BankFrame = NewFrame("Frame", "BankFrame", _G.UIParent)
_G.BankFrame._shown = false
_G.ShowUIPanel = function(panel) panel:Show() end
-- A stand-in for Blizzard's combined bag frame and the functions that open/close it.
_G.NUM_CONTAINER_FRAMES = 0
_G.ContainerFrameCombinedBags = NewFrame("Frame", "ContainerFrameCombinedBags", _G.UIParent)
_G.ContainerFrameCombinedBags._shown = false
local blizzardOpener
_G.IsAnyBagOpen = function() return ContainerFrameCombinedBags:IsShown() end
_G.ToggleAllBags = function() ContainerFrameCombinedBags:SetShown(not ContainerFrameCombinedBags:IsShown()) end
_G.OpenAllBags = function(frame)
	if ContainerFrameCombinedBags:IsShown() then return end
	blizzardOpener = frame and frame:GetName()
	ContainerFrameCombinedBags:Show()
end
_G.CloseAllBags = function(frame)
	if frame and frame:GetName() ~= blizzardOpener then return end
	blizzardOpener = nil
	ContainerFrameCombinedBags:Hide()
end
local printed = {}
_G.print = function(...) table.insert(printed, table.concat({ ... }, " ")) end

-- Load the addon in TOC order.
local ns = {}
local toc = io.open("BagSections/BagSections.toc"):read("*a")
for line in toc:gmatch("[^\r\n]+") do
	if not line:match("^#") and line:match("%S") then
		local path = "BagSections/" .. line:gsub("\\", "/")
		assert(loadfile(path))("BagSections", ns)
	end
end

local eventFrame
for _, frame in ipairs(frames) do
	if frame._scripts.OnEvent then eventFrame = frame end
end
local function Fire(event, ...) eventFrame._scripts.OnEvent(eventFrame, event, ...) end

local function check(cond, msg) if not cond then error(msg, 2) end end

-- Startup.
Fire("ADDON_LOADED", "BagSections")
Fire("PLAYER_LOGIN")
check(type(BagSectionsDB) == "table" and type(BagSectionsCharDB) == "table", "saved variables initialized")
check(not ns.Frame.IsShown(), "window starts hidden")
check(_settingsButtonSearchTags == false, "the Profiles button adds no search tags (tags added by addon code taint Settings search)")
check(BagSectionsDB.layout == "semicompact" and BagSectionsDB.bankLayout == "semicompact", "bags and bank start in Semi-compact")

-- The Quest Items section is on by default, for the whole account.
check(BagSectionsDB.autoQuest == true and BagSectionsCharDB.autoQuest == true, "Quest Items on by default")
check(#BagSectionsCharDB.sections == 1 and BagSectionsCharDB.sections[1].auto == ns.Rules.AUTO_QUEST, "new characters start with a Quest Items section")
ns.SetAutoQuest(false)
check(BagSectionsDB.autoQuest == false and #BagSectionsCharDB.sections == 0, "turning it off removes the empty section")

-- No Blizzard bag function is replaced: the window follows Blizzard's own bag state.
check(ContainerFrameCombinedBags:GetParent() ~= UIParent, "Blizzard's bag frame is tucked out of sight")
_G.ToggleAllBags()
check(ns.Frame.IsShown(), "Blizzard opening the bags shows the window")
_G.ToggleAllBags()
check(not ns.Frame.IsShown(), "Blizzard closing the bags hides the window")

-- Merchant opens bags, closing the merchant closes them; another frame does not
-- (Blizzard's own bookkeeping).
local merchant = NewFrame("Frame", "MerchantFrame")
local mail = NewFrame("Frame", "MailFrame")
_G.OpenAllBags(merchant)
check(ns.Frame.IsShown(), "OpenAllBags opens")
_G.CloseAllBags(mail)
check(ns.Frame.IsShown(), "other frame doesn't close bags")
_G.CloseAllBags(merchant)
check(not ns.Frame.IsShown(), "opener closes bags")

-- Blizzard's bag code is never run from addon code (that left it "tainted" and blocked
-- right-clicking consumables): its bag frame's methods aren't hooked, and closing the
-- window leaves Blizzard's hidden bags alone. B still toggles what's on screen.
local function RunOnUpdates()
	for _, frame in ipairs(frames) do
		if frame._scripts.OnUpdate then frame._scripts.OnUpdate(frame, 0) end
	end
end
check(rawget(ContainerFrameCombinedBags, "_methodHooks") == nil, "Blizzard's bag frame methods aren't hooked")
_G.ToggleAllBags()
check(ns.Frame.IsShown(), "B opens")
ns.Frame.Hide()
check(ContainerFrameCombinedBags:IsShown(), "closing the window doesn't run Blizzard's bag code")
RunOnUpdates()
check(not ns.Frame.IsShown(), "and it stays closed")
_G.ToggleAllBags()
check(ns.Frame.IsShown(), "next B press opens the window again")
_G.ToggleAllBags()
check(not ns.Frame.IsShown(), "and the one after closes it")
-- Escape closes Blizzard's bags without going through a hookable function.
ContainerFrameCombinedBags:Hide()
RunOnUpdates()
check(not ns.Frame.IsShown(), "window stays closed when Blizzard's bags close")
_G.ToggleAllBags()
check(ns.Frame.IsShown(), "back in step: B opens")
ContainerFrameCombinedBags:Hide()
RunOnUpdates()
check(not ns.Frame.IsShown(), "Escape closes the window")
_G.ToggleAllBags()
check(ns.Frame.IsShown(), "B opens again")

-- Hovering a bag button on the action bar glows that bag's slots (Blizzard's BagIndicator).
local function Glowing()
	local list = {}
	for _, frame in ipairs(frames) do
		local indicator = rawget(frame, "BagIndicator")
		if indicator and indicator._shown then table.insert(list, frame) end
	end
	return list
end
_G._registryCallbacks["BagSlot.OnEnter"]({}, { GetBagID = function() return 1 end })
local glowing = Glowing()
check(#glowing == 4, "hovering bag 1's button glows its 4 slots (" .. #glowing .. ")")
for _, button in ipairs(glowing) do check(button:GetBagID() == 1, "only bag 1's slots glow") end
_G._registryCallbacks["BagSlot.OnLeave"]({})
check(#Glowing() == 0, "the glow goes when the mouse leaves")

-- Item buttons get their bag from a parent frame, not from a value written on the button.
local probe = ns.ItemButtons.Get(1, 2)
check(rawget(probe, "bagID") == nil, "no bag number written onto the button")
check(probe:GetBagID() == 1 and probe:GetID() == 2, "button still knows its bag and slot")

-- Fresh session with Rest on top: pick up a Rest item and put it straight back. Rest isn't
-- a drop target for its own items, so the first highlight slot is never used; the
-- highlights must still all go away.
local function FindHighlight()
	for _, frame in ipairs(frames) do
		if frame.group and frame._shown and rawget(frame, "Border") and frame._scripts.OnReceiveDrag then
			return frame
		end
	end
end
SlashCmdList.BAGSECTIONS("new Below")
BagSectionsCharDB.sections[1].below = true
ns.RequestRefresh()
C_Container.PickupContainerItem(0, 1)
Fire("CURSOR_CHANGED")
check(FindHighlight(), "section highlighted while holding a Rest item")
C_Container.PickupContainerItem(0, 1) -- dropped back on the same slot
Fire("CURSOR_CHANGED")
check(FindHighlight() == nil, "highlights gone after dropping the item back in Rest")
ns.Rules.DeleteSection(BagSectionsCharDB, BagSectionsCharDB.sections[1].id)
ns.RequestRefresh()

-- Sections: create, drag the hearthstone in.
SlashCmdList.BAGSECTIONS("new Essentials")
local db = BagSectionsCharDB
check(#db.sections == 1 and db.sections[1].name == "Essentials", "section created by slash command")

local function FindGroupFrame(kind, key)
	for _, frame in ipairs(frames) do
		if frame.group and frame.group.kind == kind and (not key or frame.group.key == key) and frame._shown and rawget(frame, "Border") and frame._scripts.OnReceiveDrag then
			return frame
		end
	end
end

C_Container.PickupContainerItem(0, 1) -- pick up the Hearthstone
Fire("CURSOR_CHANGED")
local target = FindGroupFrame("section", db.sections[1].id)
check(target, "empty section shown as drop target while dragging")
target._scripts.OnReceiveDrag(target)
check(cursor == nil, "cursor cleared after drop")
check(db.rules.byItemID[6948] == db.sections[1].id, "hearthstone assigned by item type")
check(ItemAt(0, 1).itemID == 6948, "nothing moved physically")

-- Gear is assigned by exact item.
C_Container.PickupContainerItem(0, 3)
Fire("CURSOR_CHANGED")
target = FindGroupFrame("section", db.sections[1].id)
target._scripts.OnReceiveDrag(target)
check(db.rules.byGUID["Item-0-3-100"] == db.sections[1].id, "sword assigned by exact item")

-- Layout after assignment.
local groups = ns.Layout.Build(db, ns.Inventory.Scan())
check(groups[1].count == 2 and #groups[1].slots == 2, "Essentials has 2 items and no empty slots")
check(groups[2].kind == "rest" and #groups[2].slots == 18, "Rest has the other 18 slots")
check(groups[3].kind == "reagent", "reagent bag shown separately")

-- Dropping a sectioned item on any empty Rest slot puts it there and takes it out of
-- its section (Blizzard's button moves it; the addon's hook unassigns it).
C_Container.PickupContainerItem(0, 1)
Fire("CURSOR_CHANGED")
target = FindGroupFrame("rest")
check(target, "Rest is highlighted for a sectioned item")
local restSlot = ns.ItemButtons.Get(0, 9)
check(restSlot.bsGroupKind == "rest", "slot 0:9 is an empty Rest slot")
C_Container.PickupContainerItem(0, 9) -- what Blizzard's button does on drop
restSlot._scripts.OnReceiveDrag(restSlot)
check(db.rules.byItemID[6948] == nil, "hearthstone unassigned")
check(ITEMS["0:9"] and ITEMS["0:9"].itemID == 6948, "hearthstone placed in the slot it was dropped on")
ITEMS["0:1"], ITEMS["0:9"] = ITEMS["0:9"], nil
Fire("BAG_UPDATE_DELAYED")

-- A stale cursor answer (e.g. after cancelling a bind-on-equip prompt) shows no targets.
_G._staleCursor = { bag = 0, slot = 5 }
Fire("CURSOR_CHANGED")
check(FindGroupFrame("section") == nil, "no drop targets when nothing is really on the cursor")
_G._staleCursor = nil

-- A drag that ends without any cursor event still clears the drop targets.
C_Container.PickupContainerItem(0, 5)
Fire("CURSOR_CHANGED")
check(FindGroupFrame("section"), "drop targets shown while dragging")
cursor = nil -- the drag ends somewhere the addon doesn't hear about
local watcher
for _, frame in ipairs(frames) do
	local parent = rawget(frame, "_parent")
	if frame._scripts.OnUpdate and frame._shown and parent and parent._name == "BagSectionsFrame" then watcher = frame end
end
check(watcher, "drop-target watcher runs while dragging")
watcher._scripts.OnUpdate(watcher)
check(FindGroupFrame("section") == nil, "drop targets cleared once the cursor is empty")

-- Reagent bag items can't be assigned.
C_Container.PickupContainerItem(5, 1)
Fire("CURSOR_CHANGED")
check(FindGroupFrame("section") == nil, "no section drop targets for reagent-bag items")
ClearCursor()
Fire("CURSOR_CHANGED")

-- A quiver in bag slot 2 gets its own Ammo group, like the reagent bag: its arrows are
-- never sorted into sections or Rest, its slots aren't free bag space, and its items
-- can't be assigned to a section.
local function RestSize(list)
	for _, group in ipairs(list) do
		if group.kind == "rest" then return #group.slots end
	end
end
local restBefore = RestSize(ns.Layout.Build(db, ns.Inventory.Scan()))
local bagWindow
for _, frame in ipairs(frames) do if frame._name == "BagSectionsFrame" then bagWindow = frame end end
local freeBefore = rawget(bagWindow, "FreeSlots")._text
NUM_SLOTS[2], BAG_FAMILY[2] = 4, 1
ITEMS["2:1"] = { itemID = 1000, name = "Rough Arrow", stack = 200, maxStack = 200 }
check(ns.Inventory.IsAmmoBag(2) and not ns.Inventory.IsSectionBag(2), "a quiver is an ammo bag, not a section bag")
check(ns.Inventory.IsHandledBag(2), "the window still shows the quiver")
check(not ns.Inventory.IsAmmoBag(0) and not ns.Inventory.IsAmmoBag(1), "backpack and normal bags aren't ammo bags")
groups = ns.Layout.Build(db, ns.Inventory.Scan())
local ammoGroup
for _, group in ipairs(groups) do
	if group.kind == "ammo" then ammoGroup = group end
end
check(ammoGroup and #ammoGroup.slots == 4 and ammoGroup.count == 1, "quiver shown as its own Ammo group")
check(RestSize(groups) == restBefore, "Rest doesn't take the quiver's slots")
check(groups[#groups].kind == "ammo" and groups[#groups - 1].kind == "reagent", "Ammo comes after Reagents")
Fire("BAG_UPDATE_DELAYED")
RunOnUpdates()
check(rawget(bagWindow, "FreeSlots")._text == freeBefore,
	"quiver slots aren't counted as free bag space")
C_Container.PickupContainerItem(2, 1)
Fire("CURSOR_CHANGED")
check(FindGroupFrame("section") == nil and FindGroupFrame("rest") == nil, "no drop targets for quiver items")
ClearCursor()
Fire("CURSOR_CHANGED")
NUM_SLOTS[2], BAG_FAMILY[2], ITEMS["2:1"] = 0, nil, nil
Fire("BAG_UPDATE_DELAYED")
RunOnUpdates()

-- Menus build without errors.
local header
for _, frame in ipairs(frames) do
	if frame.group and frame.group.kind == "section" and frame._shown and frame._scripts.OnClick and rawget(frame, "Line") then header = frame end
end
check(header, "section header shown")
header._scripts.OnClick(header, "RightButton")
ns.Menu.OpenMainMenu(header)
local swordButton = ns.ItemButtons.Get(0, 3)
swordButton.hasItem = 1
ns.Menu.OpenItemMenu(swordButton)

-- Collapse via left click.
header._scripts.OnClick(header, "LeftButton")
check(db.sections[1].collapsed, "left click collapses")

-- Tooltip line.
_G.GameTooltip.GetOwner = function() return swordButton end
swordButton.bsSectionName = "Essentials"
swordButton._shown = true
local added
_G.GameTooltip.AddLine = function(_, text) added = text end
_G._tooltipPostCall(GameTooltip)
check(added and added:find("Essentials"), "tooltip shows section")

-- Built-in groups collapse on left click.
local restHeader
for _, frame in ipairs(frames) do
	if frame.group and frame.group.kind == "rest" and frame._shown and rawget(frame, "Line") then restHeader = frame end
end
restHeader._scripts.OnClick(restHeader, "LeftButton")
check(db.collapsedBuiltin.rest == true, "Rest collapses")
restHeader._scripts.OnClick(restHeader, "LeftButton")
check(db.collapsedBuiltin.rest == nil, "Rest expands")

-- Move a section below Rest.
local section = db.sections[1]
ns.Rules.SetSectionBelow(db, section.id, true)
ns.RequestRefresh()
groups = ns.Layout.Build(db, ns.Inventory.Scan())
check(groups[1].kind == "rest" and groups[2].key == section.id, "section drawn below Rest")

-- Colour picker sets the section colour.
ns.Menu.PickColour(section)
ColorPickerFrame.info.swatchFunc()
check(section.color.r == 0.1 and section.color.b == 0.3, "colour picked")
ColorPickerFrame.info.cancelFunc({ r = 0.5, g = 0.5, b = 0.5 })
check(section.color.r == 0.5, "colour restored on cancel")

-- Compact layout: one grid, outlines and names drawn; switching back keeps default working.
section.collapsed = false
ns.Menu.SetLayout("compact")
check(BagSectionsDB.layout == "compact", "layout saved")
local function CountShown(predicate)
	local n = 0
	for _, frame in ipairs(frames) do
		if frame._shown and predicate(frame) then n = n + 1 end
	end
	return n
end
local function IsLabel(frame) return frame.showTitleInTooltip and frame.group ~= nil end
check(CountShown(IsLabel) >= 3, "compact layout shows a name for each group")
local function ButtonPos(bag, slot)
	local p = ns.ItemButtons.Get(bag, slot)._point
	return p and (p[4] .. "," .. p[5])
end

-- Nothing moves while the window is open: use up an item, layout stays.
-- (the sword is in a section; without freezing, its emptied slot would jump to Rest)
local swordPos = ButtonPos(0, 3)
local sword = ITEMS["0:3"]
ITEMS["0:3"] = nil
Fire("BAG_UPDATE_DELAYED")
check(ButtonPos(0, 3) == swordPos, "slot keeps its place when its item is used up")
ITEMS["0:3"] = sword
Fire("BAG_UPDATE_DELAYED")

-- Drag into a section in compact: it reflows.
C_Container.PickupContainerItem(0, 2)
Fire("CURSOR_CHANGED")
target = FindGroupFrame("section", section.id)
check(target, "compact layout shows drop targets")
target._scripts.OnReceiveDrag(target)
check(db.rules.byItemID[2901] == section.id, "drop works in compact layout")

-- Sorting lets the layout follow items for a few seconds.
-- (the sort moves the sectioned Mining Pick into an empty Rest slot)
local emptyPos = ButtonPos(0, 8)
SlashCmdList.BAGSECTIONS("sort")
ITEMS["0:8"], ITEMS["0:2"] = ITEMS["0:2"], nil
Fire("BAG_UPDATE_DELAYED")
check(ButtonPos(0, 8) ~= emptyPos, "layout follows the sort")
sortCalls = 0
ITEMS["0:2"], ITEMS["0:8"] = ITEMS["0:8"], nil
_G._now = _G._now + 10

-- Collapsed section in compact keeps a placeholder with its name.
db.sections[1].collapsed = true
ns.RequestRefresh()
check(CountShown(IsLabel) >= 3, "collapsed section still has its name")
db.sections[1].collapsed = false

ns.Menu.SetLayout("default")
check(CountShown(IsLabel) == 0, "no compact names in default layout")

-- Quest Items section: turned off above, then catches the quest item automatically.
groups = ns.Layout.Build(db, ns.Inventory.Scan())
local function GroupOf(bag, slot)
	for _, group in ipairs(groups) do
		for _, s in ipairs(group.slots) do
			if s.bag == bag and s.slot == slot then return group end
		end
	end
end
check(GroupOf(1, 3).kind == "rest", "quest item in Rest while option is off")
ns.Menu.OpenMainMenu(NewFrame("Button")) -- the gear menu toggle reads the account setting
ns.SetAutoQuest(true)
check(BagSectionsDB.autoQuest and db.autoQuest, "turned on for the account and this character")
groups = ns.Layout.Build(db, ns.Inventory.Scan())
check(GroupOf(1, 3).name == "Quest Items", "quest item goes to Quest Items section")

-- Gather reagents from bags: on by default; reagents in normal bags join the reagent bag's
-- Reagents group (off: they stay in Rest). Sections win; dragging one to Rest keeps it
-- there; dragging back undoes it.
check(BagSectionsDB.bagReagents == true, "gathering reagents from bags is on by default")
groups = ns.Layout.Build(db, ns.Inventory.Scan(), { bagReagents = false })
check(GroupOf(0, 7).kind == "rest", "off: reagents stay in Rest")
local function Kinds()
	local list = {}
	for _, g in ipairs(groups) do list[#list + 1] = g.kind end
	return table.concat(list, ",")
end
groups = ns.Layout.Build(db, ns.Inventory.Scan(), { bagReagents = true })
check(GroupOf(0, 7).kind == "reagent", "a bag reagent joins the Reagents group")
check(GroupOf(5, 1).kind == "reagent", "with the reagent bag's slots")
check(not Kinds():find("bagreagent", 1, true), "one Reagents group, not two (" .. Kinds() .. ")")
ns.RequestRefresh()
check(ns.ItemButtons.Get(0, 7).bsGroupKind == "bagreagent" and ns.ItemButtons.Get(5, 1).bsGroupKind == "reagent",
	"in it, bag reagents keep their own drop behaviour and reagent bag slots theirs")
C_Container.PickupContainerItem(0, 7)
Fire("CURSOR_CHANGED")
local restTarget = FindGroupFrame("rest")
check(restTarget, "Rest takes a bag reagent")
restTarget._scripts.OnReceiveDrag(restTarget)
groups = ns.Layout.Build(db, ns.Inventory.Scan(), { bagReagents = true })
check(GroupOf(0, 7).kind == "rest", "dragged to Rest: stays in Rest")
C_Container.PickupContainerItem(0, 7)
Fire("CURSOR_CHANGED")
local bagReagentTarget = FindGroupFrame("reagent")
check(bagReagentTarget, "Reagents takes it back")
bagReagentTarget._scripts.OnReceiveDrag(bagReagentTarget)
groups = ns.Layout.Build(db, ns.Inventory.Scan(), { bagReagents = true })
check(GroupOf(0, 7).kind == "reagent", "and it's back in Reagents")
ns.Rules.Assign(db, { itemID = 500 }, db.sections[1].id, ns.Rules.KIND_ITEMID)
groups = ns.Layout.Build(db, ns.Inventory.Scan(), { bagReagents = true })
check(GroupOf(0, 7).kind == "section", "a section still wins over gathering")
ns.Rules.Unassign(db, { itemID = 500 })
for _, layoutName in ipairs({ "compact", "semicompact", "default" }) do
	ns.Menu.SetLayout(layoutName)
	check(ns.Frame.IsShown(), "draws in " .. layoutName)
end
-- Header lines are at least a screen pixel thick, so none vanish at scales below 1.
local headerLines = 0
for _, frame in ipairs(frames) do
	local line = rawget(frame, "Line")
	if line and frame._shown and frame.group then
		headerLines = headerLines + 1
		check(line._minPixels == 1, "header line of " .. tostring(frame.group.key) .. " is kept at least a pixel thick")
	end
end
check(headerLines > 0, "headers drawn with lines")
BagSectionsDB.bagReagents = false
ns.RequestRefresh()

-- Profiles: save, change sections, load back.
for _, init in ipairs(_G._settingsButtons) do
	if init.onClick then init.onClick(NewFrame("Button")) end
end
ns.Menu.PromptSaveProfile()
_G._lastPopup.data.onAccept("Raiding")
check(BagSectionsDB.profiles.Raiding and #BagSectionsDB.profiles.Raiding.sections == #db.sections, "profile saved")
local savedCount = #db.sections
SlashCmdList.BAGSECTIONS("new Temporary")
ns.Menu.LoadProfile("Raiding")
check(_G._lastPopup.which == "BAGSECTIONS_CONFIRM", "loading asks before removing a section")
_G._lastPopup.data.onAccept()
check(#db.sections == savedCount, "profile loaded")
ns.Menu.OpenMainMenu(header)
ns.Menu.DeleteProfile("Raiding")
_G._lastPopup.data.onAccept()
check(BagSectionsDB.profiles.Raiding == nil, "profile deleted")

-- Sorting, and sorting queued in combat.
SlashCmdList.BAGSECTIONS("sort")
check(sortCalls == 1, "sort calls SortBags")
_G._inCombat = true
ns.Sorter.Sort()
check(sortCalls == 1, "no sort in combat")
_G._inCombat = false
Fire("PLAYER_REGEN_ENABLED")
check(sortCalls == 2, "queued sort runs after combat")

-- Delete with items asks for confirmation; without items deletes directly.
local before = #db.sections
ns.Menu.DeleteSection(db.sections[1], 1)
check(_G._lastPopup and _G._lastPopup.which == "BAGSECTIONS_DELETE_SECTION", "confirmation shown")
StaticPopupDialogs.BAGSECTIONS_DELETE_SECTION.OnAccept(nil, _G._lastPopup.data)
check(#db.sections == before - 1, "section deleted")
check(next(db.rules.byGUID) == nil, "rules removed with section")

-- Semi-compact: sections side by side, Rest full width.
while #db.sections > 0 do ns.Rules.DeleteSection(db, db.sections[1].id) end
for _, name in ipairs({ "SemiA", "SemiB", "SemiC", "SemiD" }) do
	SlashCmdList.BAGSECTIONS("new " .. name)
end
local function SectionByName(name)
	for _, s in ipairs(db.sections) do if s.name == name then return s end end
end
for _, s in ipairs(db.sections) do s.below, s.collapsed = false, false end
ns.Rules.Assign(db, { itemID = 6948 }, SectionByName("SemiA").id, "itemID")
ns.Rules.Assign(db, { itemID = 2901 }, SectionByName("SemiB").id, "itemID")
ns.Rules.Assign(db, { itemID = 200 }, SectionByName("SemiC").id, "itemID")
ns.Menu.SetLayout("semicompact")
local function HeaderFor(name)
	for _, frame in ipairs(frames) do
		if frame._shown and rawget(frame, "Line") and frame.group and frame.group.name == name then return frame end
	end
end
local function HeaderForKind(kind)
	for _, frame in ipairs(frames) do
		if frame._shown and rawget(frame, "Line") and frame.group and frame.group.kind == kind then return frame end
	end
end
local a, b, c, d = HeaderFor("SemiA"), HeaderFor("SemiB"), HeaderFor("SemiC"), HeaderFor("SemiD")
check(a and b and c and d, "semi-compact shows section headers")
check(a._point[5] == b._point[5] and b._point[5] == c._point[5], "three sections share a row")
check(a._point[4] < b._point[4] and b._point[4] < c._point[4], "side by side, in order")
check(d._point[4] == 0 and d._point[5] < a._point[5], "fourth section starts the next row")
check(a._w < 150, "sections get a third of the width")
local semiRest = HeaderForKind("rest")
check(semiRest._point[4] == 0 and semiRest._w == 406, "Rest stays full width")
local hsButton = ns.ItemButtons.Get(0, 1)
check(hsButton._point[4] >= a._point[4] and hsButton._point[4] < b._point[4], "items sit inside their section's column")

-- Section spacing settings: rows and sections side by side are set separately, and never
-- closer than their minimums.
local function Gaps()
	local sa, sb, sd = HeaderFor("SemiA"), HeaderFor("SemiB"), HeaderFor("SemiD")
	return sb._point[4] - (sa._point[4] + sa._w), sa._point[5] - sd._point[5]
end
local function Near(x, y) return math.abs(x - y) <= 0.5 end
check(BagSectionsDB.semiRowSpacing == 4 and BagSectionsDB.semiColumnSpacing == 12, "section spacing defaults")
local baseColumnGap, baseRowDistance = Gaps()
check(Near(baseColumnGap, 12), "default: 12 between sections side by side, as before")
BagSectionsDB.semiColumnSpacing = 30
ns.RequestRefresh()
local columnGap, rowDistance = Gaps()
check(Near(columnGap, 30), "wider spacing side by side")
check(rowDistance == baseRowDistance, "rows don't move when only the side-by-side spacing changes")
BagSectionsDB.semiRowSpacing = 20
ns.RequestRefresh()
columnGap, rowDistance = Gaps()
check(rowDistance - baseRowDistance == 16, "rows move apart by the extra spacing")
check(Near(columnGap, 30), "side-by-side spacing unchanged by the row spacing")
BagSectionsDB.semiRowSpacing, BagSectionsDB.semiColumnSpacing = 0, 0
ns.RequestRefresh()
columnGap, rowDistance = Gaps()
check(Near(columnGap, 6) and rowDistance == baseRowDistance, "spacing never goes below the minimums (rows: the default 4 is the minimum)")
BagSectionsDB.semiRowSpacing, BagSectionsDB.semiColumnSpacing = 4, 12
ns.RequestRefresh()

-- Dynamically size columns: off by default; when on, a row's sections still fill exactly
-- the window width without overlapping, and their items stay inside their own box.
check(BagSectionsDB.semiDynamicColumns == false, "dynamic columns off by default")
local evenWidth = HeaderFor("SemiA")._w
BagSectionsDB.semiDynamicColumns = true
ns.RequestRefresh()
do
	local sa, sb, sc = HeaderFor("SemiA"), HeaderFor("SemiB"), HeaderFor("SemiC")
	check(sa._w < evenWidth and math.abs(sb._w - sa._w) <= 1 and sc._w > evenWidth, "dynamic: one item each, so the first two take what they need and the last the rest")
	check(sa._point[5] == sb._point[5] and sb._point[5] == sc._point[5], "dynamic: still one row")
	check(sa._point[4] == 0 and Near(sb._point[4], sa._w + 12) and Near(sc._point[4], sb._point[4] + sb._w + 12), "dynamic: boxes side by side with the usual gap")
	check(Near(sc._point[4] + sc._w, 406), "dynamic: the row fills the window width")
	local hs = ns.ItemButtons.Get(0, 1)
	check(hs._point[4] >= sa._point[4] and hs._point[4] + 37 <= sa._point[4] + sa._w + 0.5, "dynamic: items sit inside their section")
end
BagSectionsDB.semiDynamicColumns = false
ns.RequestRefresh()
check(HeaderFor("SemiA")._w == evenWidth, "dynamic off: even widths again")

-- Two sections on a row at 10 columns: 9 slot columns fit beside the gap, so the first
-- holds 5 per line (lined up with Rest) and the second 4, not 4 and 4.
db.rows = { { SectionByName("SemiA").id, SectionByName("SemiB").id }, { SectionByName("SemiC").id, SectionByName("SemiD").id }, { "rest" } }
ns.RequestRefresh()
do
	local sa, sb = HeaderFor("SemiA"), HeaderFor("SemiB")
	check(sa._point[5] == sb._point[5], "two per row: side by side")
	check(sa._w >= 5 * 41 - 4 and sb._w >= 4 * 41 - 4, "two per row: 5 and 4 slot columns")
	check(Near(sb._point[4] + sb._w, 406) and Near(sb._point[4] - sa._w, 12), "two per row: fills the width with the usual gap")
end
db.rows = nil
ns.RequestRefresh()


-- Rearranging: locked by default, so dragging a name does nothing.
local function Drag(hdr, x, y)
	_G._cursorX, _G._cursorY = x, -y -- content's top-left is (0, 0) in the mock
	if hdr._scripts.OnDragStart then hdr._scripts.OnDragStart(hdr) end
	if hdr._scripts.OnDragStop then hdr._scripts.OnDragStop(hdr) end
end
local secondRowFirst = ns.Rows.Get(db, 3)[2][1]
d = HeaderFor("SemiD")
Drag(d, 10, a._point[5] * -1 + 20)
check(db.rows == nil, "locked: dragging a section name changes nothing")

ns.Menu.OpenMainMenu(a)
ns.Frame.SetRearranging(true)
check(ns.Frame.IsRearranging(), "unlocked from the menu")
-- Drop SemiD onto the first row, just left of SemiB's middle: joins row 1 before SemiB.
a, b = HeaderFor("SemiA"), HeaderFor("SemiB")
d = HeaderFor("SemiD")
Drag(d, b._point[4] + 5, -a._point[5] + 40)
local first = ns.Rows.Get(db, 3)[1]
local names = {}
for _, key in ipairs(first) do names[#names + 1] = ns.Rules.GetSection(db, key).name end
check(table.concat(names, ",") == "SemiA,SemiD,SemiB,SemiC", "SemiD joined row 1 before SemiB (" .. table.concat(names, ",") .. ")")
check(secondRowFirst ~= nil, "had a second row before")
-- Drag Rest above everything: new top row.
local restHdr = HeaderForKind("rest")
Drag(restHdr, 10, -a._point[5] - 5)
check(ns.Rows.Get(db, 3)[1][1] == "rest", "Rest moved to its own row at the top")

-- Lock again.
ns.Frame.SetRearranging(false)
check(not ns.Frame.IsRearranging(), "locked again")

-- Move Reagents, Ammo and Keyring freely: off by default, so Reagents stays below Rest and
-- out of the rows. On: dragged like a section, and moved from its menu in other layouts.
local function Y(kind) return -HeaderForKind(kind)._point[5] end
check(BagSectionsDB.movableBuiltins == false, "automatic groups are fixed by default")
check(Y("reagent") > Y("rest"), "off: Reagents below Rest")
ns.Frame.SetRearranging(true)
Drag(HeaderForKind("reagent"), 10, Y("rest") - 5)
check(ns.Rows.Get(db, 3)[1][1] == "rest", "off: Reagents can't be dragged")
BagSectionsDB.movableBuiltins = true
ns.RequestRefresh()
check(Y("reagent") > Y("rest"), "on: still at the bottom until moved")
Drag(HeaderForKind("reagent"), 10, Y("rest") - 5)
check(ns.Rows.Get(db, 3)[1][1] == "reagent", "on: Reagents dragged to the top row")
check(Y("reagent") < Y("rest"), "and drawn above Rest")
check(ns.Order.IsBelow(db, "reagent") == false, "the order follows the rows")
ns.Frame.SetRearranging(false)
do
	local hdr = HeaderForKind("reagent")
	hdr._scripts.OnClick(hdr, "RightButton")
	check(_G._menuEntries[ns.L.REARRANGE_UNLOCK], "semi-compact: Reagents menu offers rearranging")
end
for _, layoutName in ipairs({ "default", "compact" }) do
	ns.Menu.SetLayout(layoutName)
	check(ns.Frame.IsShown(), "on: draws in " .. layoutName)
end
ns.Menu.SetLayout("default")
check(Y("reagent") < Y("rest"), "stacked: Reagents above Rest too")
do
	local hdr = HeaderForKind("reagent")
	hdr._scripts.OnClick(hdr, "RightButton")
	check(_G._menuEntries[ns.L.MOVE_DOWN] and _G._menuEntries[ns.L.MOVE_BELOW_REST], "stacked: Reagents menu has the move entries")
	local semiA = HeaderFor("SemiA")
	semiA._scripts.OnClick(semiA, "RightButton")
	check(_G._menuEntries[ns.L.MOVE_UP], "stacked: sections keep theirs")
end
ns.Order.SetBelow(db, "reagent", true)
ns.RequestRefresh()
check(Y("reagent") > Y("rest"), "Move below Rest puts it back below")
ns.Menu.SetLayout("compact")
check(ns.Frame.IsShown(), "compact: draws with Reagents at the end again")
ns.Order.SetBelow(db, "reagent", false)
ns.Menu.SetLayout("semicompact")
BagSectionsDB.movableBuiltins = false
ns.RequestRefresh()
for _, row in ipairs(ns.Rows.Get(db, 3)) do
	for _, key in ipairs(row) do check(key ~= "reagent", "off again: Reagents leaves the rows") end
end
check(Y("reagent") > Y("rest"), "off again: Reagents back at the bottom")

ns.Menu.OpenMainMenu(a)
ns.Menu.SetLayout("default")
check(HeaderFor("SemiA")._w == 406, "default layout: full width again")

-- Appearance settings.
check(BagSectionsDB.blizzardBorder == true and BagSectionsDB.backgroundStyle == "dark", "appearance defaults")
local mainFrame = _G.BagSectionsFrame
for _, frame in ipairs(frames) do if frame._name == "BagSectionsFrame" then mainFrame = frame end end
local border = rawget(mainFrame, "BlizzardBorder")
local blizzBg = rawget(mainFrame, "BlizzardBackground")
check(border and border._layout == "ButtonFrameTemplateNoPortrait" and border._shown, "Blizzard border shown by default")
check(blizzBg and not blizzBg._shown, "dark background by default")
BagSectionsDB.blizzardBorder = false
BagSectionsDB.backgroundStyle = "blizzard"
BagSectionsDB.backgroundAlpha = 0.5
ns.Frame.ApplyAppearance()
check(not border._shown and blizzBg._shown, "settings switch border and background")
BagSectionsDB.blizzardBorder, BagSectionsDB.backgroundStyle, BagSectionsDB.backgroundAlpha = true, "dark", 0.94
ns.Frame.ApplyAppearance()

-- Section name tooltips can be turned off.
local anyHeader = HeaderForKind("rest")
local tooltipShown = false
_G.GameTooltip.Show = function() tooltipShown = true end
BagSectionsDB.sectionTooltips = false
anyHeader._scripts.OnEnter(anyHeader)
check(not tooltipShown, "no tooltip when turned off")
BagSectionsDB.sectionTooltips = true
anyHeader._scripts.OnEnter(anyHeader)
check(tooltipShown, "tooltip when on")

-- Footer: tracked currencies sit left of the gold while they fit, and get their own
-- lines above it (never past the window edge) when they don't.
local function Currencies()
	local shown = {}
	for _, frame in ipairs(frames) do
		if rawget(frame, "Count") and rawget(frame, "Icon") and frame._shown then table.insert(shown, frame) end
	end
	return shown
end
local money = rawget(mainFrame, "Money")
check(#Currencies() == 0, "no currencies shown when none are tracked")
local baseHeight = mainFrame._h
_G._currencies = { { name = "Honor", quantity = 50 } }
Fire("CURRENCY_DISPLAY_UPDATE")
check(#Currencies() == 1, "tracked currency shown")
check(Currencies()[1]._point[5] == money._point[5], "a currency that fits sits on the gold's line")
check(mainFrame._h == baseHeight, "window keeps its height when currencies fit")
_G._currencies = {}
for i = 1, 8 do
	table.insert(_G._currencies, { name = "Currency " .. i, quantity = 1234567 })
end
_G._registryCallbacks["TokenFrame.OnTokenWatchChanged"]()
local shown = Currencies()
check(#shown == 8, "every tracked currency shown")
check(shown[1].Count._text == "1234K", "long amounts are shortened")
local pad = ns.Frame.SidePadding()
for _, currency in ipairs(shown) do
	check(currency._point[5] > money._point[5], "currencies that don't fit go above the gold")
	-- Anchored by its right edge, this far in from the window's right side.
	check(-currency._point[4] >= pad, "currencies stay inside the right edge")
	check(-currency._point[4] + currency._w <= mainFrame._w - pad, "currencies never run past the left edge")
end
check(mainFrame._h > baseHeight, "window grows to fit the currency lines")
_G._currencies = {}
Fire("CURRENCY_DISPLAY_UPDATE")
check(#Currencies() == 0 and mainFrame._h == baseHeight, "untracked currencies disappear again")

-- Font sizes come from Settings and change the header height.
check(BagSectionsDB.sectionFontSize == 12 and BagSectionsDB.moneyFontSize == 12 and BagSectionsDB.slotsFontSize == 10, "font size defaults")
BagSectionsDB.sectionFontSize, BagSectionsDB.moneyFontSize, BagSectionsDB.slotsFontSize = 18, 16, 14
ns.Frame.ApplyFonts()
check(_G.BagSectionsFont_section._size == 18 and _G.BagSectionsFont_sectionSmall._size == 16, "section fonts follow the setting")
check(_G.BagSectionsFont_money._size == 16 and _G.BagSectionsFont_slots._size == 14, "footer fonts follow the setting")
check(_G.GameFontNormal._size == 12, "Blizzard's own font unchanged")
check(HeaderForKind("rest")._h == 26, "headers grow with a bigger font")
check(mainFrame._h > baseHeight, "footer grows with a bigger font")
BagSectionsDB.sectionFontSize, BagSectionsDB.moneyFontSize, BagSectionsDB.slotsFontSize = 12, 12, 10
ns.Frame.ApplyFonts()
check(mainFrame._h == baseHeight, "back to the default size")

-- Bank window: right-click the Bags title before ever visiting a bank.
local bankWindow
for _, frame in ipairs(frames) do if frame._name == "BagSectionsBankFrame" then bankWindow = frame end end
local function CachedBankButtons()
	local list = {}
	for _, frame in ipairs(frames) do
		if frame._type == "ItemButton" and frame._template == nil and not rawget(frame, "Lock") and frame._shown and frame:IsVisible() then table.insert(list, frame) end
	end
	return list
end
local function LiveBankButtons()
	local list = {}
	for _, frame in ipairs(frames) do
		if frame._template == "ContainerFrameItemButtonTemplate" and frame._shown and frame:IsVisible() and frame:GetBagID() == 6 then table.insert(list, frame) end
	end
	return list
end
local bankFooter = function() return rawget(bankWindow, "Money")._text end
local titleButton = rawget(mainFrame, "TitleButton")
check(titleButton, "the Bags title is clickable")
titleButton._scripts.OnClick(titleButton, "RightButton")
check(bankWindow:IsShown(), "right-clicking the title opens the bank window")
check(bankFooter() == "Visit a bank once to see it here" and #CachedBankButtons() == 0, "explains how to fill it before the first visit")
titleButton._scripts.OnClick(titleButton, "RightButton")
check(not bankWindow:IsShown(), "right-clicking again closes it")

-- At the banker: Blizzard's bank opens but is moved out of sight; this window takes over,
-- with live item buttons, and a snapshot is taken (character bank only).
_G._atBank = true
Fire("BANKFRAME_OPENED")
ShowUIPanel(BankFrame)
check(BankFrame:IsShown() and BankFrame:GetParent() ~= UIParent, "Blizzard's bank stays open, out of sight")
check(bankWindow:IsShown(), "the bank window opens at the banker")
check(bankFooter() == "Live", "says it's live while at the bank")
check(#LiveBankButtons() == 4, "live buttons for every slot of the bank tab")
check(BagSectionsDB.bankColumns == 15 and BagSectionsDB.bankScale == 1, "bank size defaults: 15 columns")
check(bankWindow._w > mainFrame._w * 1.4, "the bank window is about half as wide again as the bags")
BagSectionsDB.bankColumns = 10
ns.BankFrame.RequestRefresh()
check(math.abs(bankWindow._w - mainFrame._w) < 1, "bank columns set separately from the bags'")
BagSectionsDB.bankColumns = 15
ns.BankFrame.RequestRefresh()
check(rawget(bankWindow, "FreeSlots")._text == "3 / 4", "bank free slots (the account bank is ignored)")
check(BagSectionsCharDB.bank and #BagSectionsCharDB.bank.tabs == 2 and BagSectionsCharDB.bank.tabs[1].bag == 6, "character bank remembered, with its bag")

-- Bag slots along the bottom like Blizzard's bank: every slot, bought or not, the bag in a
-- bought slot can be picked up and swapped, and the next slot's price next to Buy slot.
local function BagSlotButtons()
	local list = {}
	for _, frame in ipairs(frames) do
		if frame._type == "ItemButton" and rawget(frame, "Lock") and frame._shown then table.insert(list, frame) end
	end
	table.sort(list, function(x, y) return x.slotIndex < y.slotIndex end)
	return list
end
local setupPopup = _G._lastPopup -- the first-visit questions, checked below
local bagSlots = BagSlotButtons()
check(#bagSlots == 3, "every bank bag slot shows (slots 2 to 4)")
local function SlotX(button) return button._point[4] * 0.75 end
check(SlotX(bagSlots[2]) - SlotX(bagSlots[1]) == 37.5, "slots are spaced like Blizzard's bank (50 units at 0.75 scale)")
check(rawget(bagSlots[1]:GetNormalTexture(), "_w") == 46, "the slot frame art sits around the button, not at 64x64")
check(bagSlots[1].bought and bagSlots[1].hasBag and not bagSlots[1].Lock._shown, "a bought slot shows its bag")
check(not bagSlots[2].bought and bagSlots[2].Lock._shown and bagSlots[3].Lock._shown, "slots not bought yet show a padlock")
bagSlots[1]._scripts.OnEnter(bagSlots[1])
local bankGlow = Glowing()
check(#bankGlow == 0 or bankGlow[1]:GetBagID() == 7, "hovering a bank bag slot glows only that bag's slots")
bagSlots[1].bagID = 6 -- the test bank's items are all in bag 6; check the glow follows the slot's bag
bagSlots[1]._scripts.OnEnter(bagSlots[1])
check(#Glowing() == 4, "hovering glows every slot of that bank bag")
bagSlots[1]._scripts.OnLeave(bagSlots[1])
check(#Glowing() == 0, "and stops when the mouse leaves")
bagSlots[1]._scripts.OnClick(bagSlots[1])
check(cursor and cursor.bag == -2 and cursor.slot == 2, "clicking a bought slot picks up its bag, to swap it")
-- Blizzard's IsValid errors on the location of a bag picked up from a bank bag slot; the
-- drop targets must cope (the bag isn't an item to sort, so nothing lights up).
_G._badCursorLocation = { IsValid = function() error("bad argument #1 to 'DoesItemExist'") end }
Fire("CURSOR_CHANGED")
ns.RequestRefresh()
check(FindGroupFrame("section") == nil, "a bag picked up from a bank bag slot causes no error")
_G._badCursorLocation = nil
cursor = nil
Fire("CURSOR_CHANGED")
check(BagSectionsCharDB.bank.bagSlots and BagSectionsCharDB.bank.bagSlots.max == 4 and BagSectionsCharDB.bank.bagSlots.slots[2].link, "the bag slots are remembered too")
local buyButton, costText
for _, frame in ipairs(frames) do
	if frame._template == "BankPanelPurchaseButtonScriptTemplate, UIPanelButtonTemplate" and frame._text == "Buy slot" then buyButton = frame end
	if frame._type == "FontString" and type(frame._text) == "string" and frame._text:find("100000", 1, true) then costText = frame end
end
check(buyButton and buyButton._shown, "Buy slot shows at the bank")
check(costText and costText._shown, "with the price of the next slot next to it")
-- Buying goes through Blizzard's purchase button template (its own click code and dialog),
-- set to the character bank, so it isn't blocked.
check(buyButton._attrs.overrideBankType == 0, "Buy slot is Blizzard's purchase button for the character bank")
bagSlots[2]._scripts.OnEnter(bagSlots[2])
local proxy
for _, frame in ipairs(frames) do
	if frame._template == "BankPanelPurchaseButtonScriptTemplate" then proxy = frame end
end
check(proxy and proxy._shown and proxy._attrs.overrideBankType == 0, "hovering a padlocked slot puts Blizzard's purchase button over it")
proxy._scripts.OnLeave(proxy)
check(not proxy._shown, "and takes it away again")
_G._lastPopup = setupPopup
check(rawget(rawget(bankWindow, "BlizzardBorder"), "_layout") == "PortraitFrameTemplate", "Blizzard's bank border, with the portrait corner")
check(BagSectionsCharDB.bank.tabs[1].items[2].id == 700, "with its items in their slots")
check(BagSectionsCharDB.bank.tabs[1].items[2].guid == "Item-6-2-700", "and their GUIDs, so gear keeps its section away from the bank")

-- First visit: set up bank sections. Copy the bag sections, add a Reagents section.
check(_G._lastPopup and _G._lastPopup.data.onAccept, "first visit asks about bank sections")
check(BagSectionsCharDB.bankSetupDone, "only asked once")
local bankDB = BagSectionsCharDB.bankSections
-- Quest Items is one setting for the bags and the bank: it's on, so the bank has it too.
local function OwnSections(list)
	local own = {}
	for _, s in ipairs(list.sections) do
		if not s.auto then table.insert(own, s) end
	end
	return own
end
local function AutoSection(list, auto)
	for _, s in ipairs(list.sections) do
		if s.auto == auto then return s end
	end
end
check(ns.db.autoQuest and bankDB.autoQuest and AutoSection(bankDB, ns.Rules.AUTO_QUEST), "the bank has a Quest Items section while the setting is on")
check(ns.db.bankReagents and bankDB.autoReagent and AutoSection(bankDB, ns.Rules.AUTO_REAGENT), "and a Reagents section, on by default")
local bagSectionCount = #BagSectionsCharDB.sections
local missingBefore = #ns.Rules.MissingSections(BagSectionsCharDB, bankDB)
local introPopup = _G._lastPopup
_G._lastPopup.data.onAccept() -- yes, set up
check(_G._lastPopup ~= introPopup and _G._lastPopup.data.onAccept, "then asks about copying")
local copyPopup = _G._lastPopup
_G._lastPopup.data.onAccept() -- yes, copy
check(_G._lastPopup == copyPopup, "no question about a Reagents section: it's a setting")
check(#OwnSections(bankDB) == missingBefore and missingBefore > 0, "bag sections copied to the bank")
check(#BagSectionsCharDB.sections == bagSectionCount, "the bags' sections are unchanged")
check(OwnSections(bankDB)[1].name == ns.Rules.MissingSections(BagSectionsCharDB, { sections = {} })[1].name, "same names, same order")
check(#ns.Rules.MissingSections(BagSectionsCharDB, bankDB) == 0, "nothing left to copy")
-- Turning Quest Items off takes it out of the bags and the bank; on puts it back in both.
ns.SetAutoQuest(false)
check(not AutoSection(BagSectionsCharDB, ns.Rules.AUTO_QUEST) and not AutoSection(bankDB, ns.Rules.AUTO_QUEST), "Quest Items off: gone from bags and bank")
ns.SetAutoQuest(true)
check(AutoSection(BagSectionsCharDB, ns.Rules.AUTO_QUEST) and AutoSection(bankDB, ns.Rules.AUTO_QUEST), "Quest Items on: back in bags and bank")
ns.SetBankReagents(false)
check(not bankDB.autoReagent and not AutoSection(bankDB, ns.Rules.AUTO_REAGENT), "bank Reagents off: gone")
ns.SetBankReagents(true)
check(AutoSection(bankDB, ns.Rules.AUTO_REAGENT), "bank Reagents on: back")
-- Both are settings only, not in the gear menus.
ns.Menu.OpenMainMenu(UIParent)
check(_G._menuEntries[ns.L.SHOW_EMPTY] and not _G._menuEntries[ns.L.QUEST_SECTION], "bags' gear menu: no Quest Items switch")
ns.Menu.OpenBankMenu(bankWindow)
check(_G._menuEntries[ns.L.SHOW_EMPTY] and not _G._menuEntries[ns.L.QUEST_SECTION] and not _G._menuEntries[ns.L.BANK_REAGENT_SECTION], "bank's gear menu: no Quest Items or Reagents switch")

-- Copied sections are linked to the bag section they came from: they share items.
local bankSection = OwnSections(bankDB)[1]
local bagPartner = ns.Rules.FindByLink(BagSectionsCharDB, bankSection.link)
check(bankSection.link and bagPartner and bagPartner.name == bankSection.name, "copies are linked to their bag section")
ns.BankFrame.RequestRefresh()
C_Container.PickupContainerItem(6, 2) -- the Old Robe, in the bank
Fire("CURSOR_CHANGED")
local bankTarget = FindGroupFrame("section", bankSection.id)
check(bankTarget, "bank sections light up for a bank item")
bankTarget._scripts.OnReceiveDrag(bankTarget)
check(bankDB.rules.byItemID[700] == bankSection.id or bankDB.rules.byGUID["Item-6-2-700"] == bankSection.id, "assigned in the bank")
check(ns.Rules.Classify(BagSectionsCharDB, { itemID = 700, guid = "Item-6-2-700" }) == bagPartner.id, "and in the linked bag section, so it lands there when withdrawn")
-- An item filed in the bags is already in the matching bank section when deposited.
ns.Rules.AssignLinked(BagSectionsCharDB, bankDB, { itemID = 300 }, bagPartner.id, ns.Rules.KIND_ITEMID)
check(ns.Rules.Classify(bankDB, { itemID = 300 }) == bankSection.id, "bag assignment carries over to the bank")
ns.Rules.UnassignLinked(bankDB, BagSectionsCharDB, { itemID = 300 })
check(ns.Rules.Classify(BagSectionsCharDB, { itemID = 300 }) == ns.Rules.REST, "removing it in the bank removes it in the bags too")
-- A section made only in the bank stays the bank's own.
ns.Menu.PromptNewSection(nil, ns.BankFrame)
_G._lastPopup.data.onAccept("Bank only")
local bankOnly = bankDB.sections[#bankDB.sections]
check(bankOnly.name == "Bank only" and not bankOnly.link, "a new empty bank section isn't linked")
ns.Rules.AssignLinked(bankDB, BagSectionsCharDB, { itemID = 800 }, bankOnly.id, ns.Rules.KIND_ITEMID)
check(BagSectionsCharDB.rules.byItemID[800] == nil, "its items don't touch the bags")
ns.Rules.DeleteSection(bankDB, bankOnly.id)
-- Dropping a bag item on a bank section puts it in the bank, in that section.
C_Container.PickupContainerItem(0, 2) -- Mining Pick, in the bags
Fire("CURSOR_CHANGED")
bankTarget = FindGroupFrame("section", bankSection.id)
bankTarget._scripts.OnReceiveDrag(bankTarget)
check(ITEMS["0:2"] == nil and (ITEMS["6:1"] or {}).itemID == 2901, "the item moved into a free bank slot")
check(bankDB.rules.byItemID[2901] == bankSection.id, "and into the bank section")
ITEMS["0:2"], ITEMS["6:1"] = ITEMS["6:1"], nil -- put it back for the tests below
ns.Rules.Unassign(bankDB, { itemID = 2901 })
-- The bank's menus work on the bank's sections.
ns.Menu.OpenBankMenu(bankWindow)
local bankHeader
for _, frame in ipairs(frames) do
	if frame._shown and rawget(frame, "Line") and frame.group and frame.group.key == bankSection.id then bankHeader = frame end
end
check(bankHeader, "bank section header shown")
bankHeader._scripts.OnClick(bankHeader, "RightButton")
ns.Menu.PromptRename(bankSection, ns.BankFrame)
_G._lastPopup.data.onAccept("Renamed in bank")
check(bankSection.name == "Renamed in bank" and bagPartner.name ~= "Renamed in bank", "renaming a bank section leaves the bags alone")
check(ns.Rules.FindByLink(BagSectionsCharDB, bankSection.link) == bagPartner, "and keeps the link")
-- "New section" offers the other side's sections that have no partner yet.
local fresh = ns.Rules.CreateSection(BagSectionsCharDB, "Fresh")
ns.Menu.OpenBankMenu(bankWindow)
check(#ns.Rules.MissingSections(BagSectionsCharDB, bankDB) == 1, "the bags have one section the bank doesn't")
ns.Rules.CopySections(BagSectionsCharDB, bankDB, { fresh })
check(fresh.link and ns.Rules.FindByLink(bankDB, fresh.link), "picking it creates a linked bank section")
ns.Menu.OpenMainMenu(NewFrame("Button"))

-- Items moved at the bank update the snapshot.
ITEMS["6:3"], ITEMS["6:2"] = ITEMS["6:2"], nil
Fire("PLAYERBANKSLOTS_CHANGED")
check(BagSectionsCharDB.bank.tabs[1].items[3] and not BagSectionsCharDB.bank.tabs[1].items[2], "snapshot follows changes at the bank")

-- "Move all to bank" / "Move all to bags" on a section header, while at the bank.
local savedItems = {}
for key, item in pairs(ITEMS) do savedItems[key] = item end
ns.Rules.AssignLinked(BagSectionsCharDB, bankDB, { itemID = 6948 }, bagPartner.id, ns.Rules.KIND_ITEMID)
ns.Rules.AssignLinked(BagSectionsCharDB, bankDB, { itemID = 300 }, bagPartner.id, ns.Rules.KIND_ITEMID)
local function SectionHeader(key, bagCheck)
	for _, frame in ipairs(frames) do
		local group = frame._shown and rawget(frame, "Line") and frame.group
		if group and group.key == key and group.slots[1] and bagCheck(group.slots[1].bag) then return frame end
	end
end
ns.RequestRefresh()
local bagHeader = SectionHeader(bagPartner.id, ns.Inventory.IsSectionBag)
check(bagHeader and bagHeader.group.count >= 2, "bag section with items")
bagHeader._scripts.OnClick(bagHeader, "RightButton")
check(_G._menuEntries[ns.L.MOVE_ALL_TO_BANK] and not _G._menuEntries[ns.L.MOVE_ALL_TO_BAGS], "at the bank, a bag section offers Move all to bank")
ns.Mover.MoveGroup(bagHeader.group, true)
local inBank = {}
for slot = 1, 4 do local i = ITEMS["6:" .. slot]; if i then inBank[i.itemID] = true end end
check(ITEMS["0:1"] == nil and ITEMS["1:2"] == nil and inBank[6948] and inBank[300] and inBank[700], "the section's items moved into the bank")
for _, slot in ipairs(bagHeader.group.slots) do check(not ITEMS[slot.bag .. ":" .. slot.slot], "every item of the section left the bags") end
check(not ns.Mover.IsBusy() and not CursorHasItem(), "the move finished with nothing left on the cursor")
ns.BankFrame.RequestRefresh()
bankHeader = SectionHeader(bankSection.id, ns.Inventory.IsBankBag)
check(bankHeader and bankHeader.group.count >= 3, "the linked bank section has them, and the Old Robe")
bankHeader._scripts.OnClick(bankHeader, "RightButton")
check(_G._menuEntries[ns.L.MOVE_ALL_TO_BAGS], "a bank section offers Move all to bags")
ns.Mover.MoveGroup(bankHeader.group, false)
for _, slot in ipairs(bankHeader.group.slots) do check(not ITEMS[slot.bag .. ":" .. slot.slot], "everything in it moved to the bags") end
local inBags = {}
for _, slot in ipairs(ns.Inventory.Scan()) do if slot.item then inBags[slot.item.itemID] = true end end
check(inBags[6948] and inBags[300] and inBags[700], "back in the bags, with the Old Robe")
check(#printed == 0 or not printed[#printed]:find("Moved", 1, true), "no message when everything fits")
for key in pairs(ITEMS) do ITEMS[key] = nil end
for key, item in pairs(savedItems) do ITEMS[key] = item end
ns.Rules.UnassignLinked(BagSectionsCharDB, bankDB, { itemID = 6948 })
ns.Rules.UnassignLinked(BagSectionsCharDB, bankDB, { itemID = 300 })
Fire("PLAYERBANKSLOTS_CHANGED")
ns.RequestRefresh()
-- The bags' Reagents (not a section) has Move all too; reagents come back to the reagent bag.
savedItems = {}
for key, item in pairs(ITEMS) do savedItems[key] = item end
local function GroupHeader(kind)
	for _, frame in ipairs(frames) do
		local group = frame._shown and rawget(frame, "Line") and frame.group
		if group and group.kind == kind then return frame end
	end
end
ITEMS["5:2"], ITEMS["0:7"] = ITEMS["0:7"], nil -- the cloth into the reagent bag too
ns.RequestRefresh()
local reagentHeader = GroupHeader("reagent")
check(reagentHeader and reagentHeader.group.count == 2, "the bags' Reagents: the reagent bag's herb and cloth")
reagentHeader._scripts.OnClick(reagentHeader, "RightButton")
check(_G._menuEntries[ns.L.MOVE_ALL_TO_BANK] and _G._menuEntries[ns.L.COLLAPSE], "right-clicking Reagents offers Collapse and Move all to bank")
ns.Mover.MoveGroup(reagentHeader.group, true)
check(not ITEMS["5:1"] and not ITEMS["5:2"], "reagents moved into the bank")
ns.BankFrame.RequestRefresh()
local bankReagents = AutoSection(bankDB, ns.Rules.AUTO_REAGENT)
local bankReagentHeader = SectionHeader(bankReagents.id, ns.Inventory.IsBankBag)
check(bankReagentHeader, "the cloth is in the bank's Reagents section")
bankReagentHeader._scripts.OnClick(bankReagentHeader, "RightButton")
check(_G._menuEntries[ns.L.MOVE_ALL_TO_BAGS], "the bank's Reagents offers Move all to bags")
ns.Mover.MoveGroup(bankReagentHeader.group, false)
check((ITEMS["5:1"] or ITEMS["5:2"] or {}).itemID == 500, "the cloth went back to the reagent bag")
for key in pairs(ITEMS) do ITEMS[key] = nil end
for key, item in pairs(savedItems) do ITEMS[key] = item end
Fire("PLAYERBANKSLOTS_CHANGED")
ns.RequestRefresh()

-- Sorting, and a layout of its own.
rawget(bankWindow, "SortButton")._scripts.OnClick(nil, "LeftButton")
check(_G._bankSorted == 0, "the sort button sorts the character bank")
BagSectionsDB.bankLayout = "compact"
ns.BankFrame.RequestRefresh()
check(BagSectionsDB.layout ~= "compact", "the bank's layout doesn't change the bags'")
for _, layoutName in ipairs({ "semicompact", "default" }) do
	BagSectionsDB.bankLayout = layoutName
	ns.BankFrame.RequestRefresh()
	check(#LiveBankButtons() == 4, "bank draws in " .. layoutName)
end
ns.Menu.OpenBankMenu(bankWindow)

-- Closing the window at the bank ends the banker conversation; leaving closes the window.
bankWindow:Hide()
check(_G._bankClosed, "closing the bank window closes the bank")
bankWindow:Show()
_G._atBank = false
Fire("BANKFRAME_CLOSED")
check(not bankWindow:IsShown(), "leaving the bank closes the window")

-- Away from the bank: the snapshot, read only.
ITEMS["6:3"] = nil
Fire("BAG_UPDATE_DELAYED")
check(BagSectionsCharDB.bank.tabs[1].items[3], "nothing is read away from the bank")
SlashCmdList.BAGSECTIONS("bank")
check(bankWindow:IsShown() and #CachedBankButtons() == 4 and #LiveBankButtons() == 0, "the snapshot, with its own buttons")
check(bankFooter() == "Updated just now", "says how old the snapshot is")
check(#BagSlotButtons() == 3 and BagSlotButtons()[1].hasBag, "away from the bank, the bag slots show as they were")
check(not buyButton._shown, "no Buy slot away from the bank")
C_Container.PickupContainerItem(0, 5)
Fire("CURSOR_CHANGED")
check(FindGroupFrame("section", bankSection.id) == nil, "away from the bank, bank sections don't take drops")
ClearCursor()
Fire("CURSOR_CHANGED")
local robe
for _, button in ipairs(CachedBankButtons()) do if button.link then robe = button end end
robe._scripts.OnClick(robe)
check(_G._linked == "link", "Shift-click links a bank item")
check(rawget(bankWindow, "FreeSlots")._font == _G.BagSectionsFont_slots, "bank footer uses the free slots font")
SlashCmdList.BAGSECTIONS("bank")
check(not bankWindow:IsShown(), "/bs bank closes it again")

-- Settings preview: Blizzard closes the bags while its Settings panel is open, so on
-- BagSections' settings page the window stays open above the panel to show changes.
local function OpenSettings(page)
	_G._settingsPage = page
	SettingsPanel:Show()
	RunOnUpdates()
end
local function CloseSettings()
	SettingsPanel:Hide()
	RunOnUpdates()
end
local mainTitle = rawget(mainFrame, "Title")
if ns.Frame.IsShown() then _G.ToggleAllBags() end
check(not ns.Frame.IsShown(), "bags closed before opening settings")
OpenSettings({}) -- another addon's or Blizzard's page
check(not ns.Frame.IsShown(), "no preview on other settings pages")
OpenSettings(_G._bsCategory)
check(ns.Frame.IsShown() and ns.Frame.IsPreviewing(), "preview opens on BagSections' page")
check(mainFrame._strata == "DIALOG", "preview shows above the settings panel")
check(mainTitle._text == "Bags (preview)", "title says it's a preview")
BagSectionsDB.columns = 12
ns.RequestRefresh()
check(HeaderForKind("rest")._w > 406, "preview follows a setting change straight away")
BagSectionsDB.columns = 10
ns.RequestRefresh()
RunOnUpdates() -- Blizzard's bags are closed: the bag watcher must not close the preview
check(ns.Frame.IsShown(), "preview stays open while on the page")
_G.ToggleAllBags() -- B is refused while the panel is open; nothing changes
check(ns.Frame.IsShown(), "preview survives a B press")
OpenSettings({})
check(not ns.Frame.IsShown() and not ns.Frame.IsPreviewing(), "leaving the page closes the preview it opened")
check(mainFrame._strata == "MEDIUM" and mainTitle._text == "Bags", "back to normal")
OpenSettings(_G._bsCategory)
CloseSettings()
check(not ns.Frame.IsShown(), "closing settings closes the preview")
-- Bags that were open before settings stay open afterwards.
_G.ToggleAllBags()
check(ns.Frame.IsShown(), "bags open")
OpenSettings(_G._bsCategory)
CloseSettings()
check(ns.Frame.IsShown(), "bags that were already open stay open")

-- Share and import a profile code.
ns.Menu.PromptSaveProfile()
_G._lastPopup.data.onAccept("Shared")
ns.Menu.ShareProfile("Shared")
check(_G._lastPopup.which == "BAGSECTIONS_SHARE_CODE" and _G._lastPopup.data.code:find("^BagSections1:"), "share shows a code")
local shared = _G._lastPopup.data.code
local imported = ns.Menu.ImportCode(shared)
check(imported == "Shared (2)" and BagSectionsDB.profiles[imported], "import saves it under a free name")
check(#BagSectionsDB.profiles[imported].sections == #BagSectionsDB.profiles.Shared.sections, "imported profile matches")
check(ns.Menu.ImportCode("nonsense") == nil, "bad code rejected")
ns.Menu.OpenProfileMenu(anyHeader)

-- Loading a profile without a Quest Items section keeps one while the account setting is on.
BagSectionsDB.profiles.NoQuest = { sections = { { name = "Only" } } }
_G._lastPopup = nil
ns.Menu.LoadProfile("NoQuest")
if _G._lastPopup and _G._lastPopup.which == "BAGSECTIONS_CONFIRM" then _G._lastPopup.data.onAccept() end
local hasQuest = false
for _, s in ipairs(BagSectionsCharDB.sections) do
	if s.auto == ns.Rules.AUTO_QUEST then hasQuest = true end
end
check(hasQuest and BagSectionsCharDB.autoQuest, "Quest Items follows the account setting after loading a profile")

-- Every event handler runs without error.
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE", "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED", "INVENTORY_SEARCH_UPDATE", "GET_ITEM_INFO_RECEIVED", "MERCHANT_SHOW" }) do
	Fire(event)
end

-- Other characters: every character's bags, bank and sections are saved account-wide.
local me = BagSectionsDB.characters["Toby-Hardcore"]
check(me and me.class == "WARRIOR" and me.money == 12345, "this character is saved for the others")
local altSavedItems = {}
for _, tab in ipairs(me.bags and me.bags.tabs or {}) do
	for slot, item in pairs(tab.items) do altSavedItems[tab.bag .. ":" .. slot] = item end
end
for key, item in pairs(ITEMS) do
	local bag = tonumber(key:match("^(-?%d+)"))
	if bag >= 0 and bag <= 5 then
		check(altSavedItems[key] and altSavedItems[key].id == item.itemID, "its bags are saved slot by slot (" .. key .. ")")
	end
end
local savedSword
for _, item in pairs(altSavedItems) do if item.id == 100 then savedSword = item end end
check(savedSword and savedSword.guid, "gear keeps its GUID")
check(me.bank and me.bank == BagSectionsCharDB.bank and #me.bank.tabs > 0, "and its bank")
check(me.sections and me.sections.sections[1] and me.sections.bank == nil, "and its sections, without the bank snapshot inside")
SlashCmdList.BAGSECTIONS("alts")
check(not ns.AltFrame.IsShown(), "no other characters yet: the viewer stays closed")
-- While logging out the game answers with no bag slots and 0 gold: the saved copy keeps
-- the bags and gold it had.
-- It can also give another ruleset name then: the character is still saved under its own.
local realSlots, realMoney, realRuleset = NUM_SLOTS, _G.GetMoney, _G.GetRealmName
NUM_SLOTS = {}
_G.GetMoney = function() return 0 end
_G.GetRealmName = function() return "CAMWOW EU5 Realm 4 PvP" end
Fire("PLAYER_LOGOUT")
NUM_SLOTS, _G.GetMoney, _G.GetRealmName = realSlots, realMoney, realRuleset
me = BagSectionsDB.characters["Toby-Hardcore"]
check(me.money == 12345 and me.bags and #me.bags.tabs > 0, "logging out doesn't wipe the saved bags and gold")
savedCount = 0
for _ in pairs(BagSectionsDB.characters) do savedCount = savedCount + 1 end
check(savedCount == 1 and me.realm == "Hardcore", "logging out doesn't save the character a second time under another ruleset")
-- Log in as someone else: Toby's saved copy is what they see.
local saved = me
BagSectionsDB.characters = { ["Toby-Hardcore"] = saved }
_G._playerName = "Alt"
NUM_SLOTS = {} -- the alt's bags are empty
Fire("PLAYER_LOGIN")
NUM_SLOTS = realSlots
Fire("PLAYER_LOGOUT")
check(BagSectionsDB.characters["Alt-Hardcore"], "the alt is saved too")
-- Shift over an item: every character's count of it, you first.
local lines = {}
_G.GameTooltip.AddLine = function(_, text) table.insert(lines, text) end
_G.GameTooltip.AddDoubleLine = function(_, left, right) table.insert(lines, left .. "=" .. right) end
_G.GameTooltip.GetOwner = function() return nil end
local hints = {}
local realHint = _G.GameTooltip_AddInstructionLine
_G.GameTooltip_AddInstructionLine = function(_, text) table.insert(hints, text) end
_G._tooltipPostCall(GameTooltip, { id = 200 })
check(#lines == 0, "no counts without Shift")
check(hints[1] == "<Hold Shift for other characters>", "but a hint, since Toby has some: " .. tostring(hints[1]))
hints = {}
_G._tooltipPostCall(GameTooltip, { id = 99999 })
check(#hints == 0, "no hint when no other character has the item")
_G.GameTooltip_AddInstructionLine = realHint
_G._shiftDown = true
_G._tooltipPostCall(GameTooltip, { id = 200 })
check(lines[2] and lines[2]:find("^.-Alt.-=None$"), "you first, with none: " .. tostring(lines[2]))
check(lines[3] and lines[3]:find("Toby.-=Bags: 5$"), "then Toby's potions: " .. tostring(lines[3]))
check(lines[4] == "Total=5", "then the total")
-- Pressing Shift with the tooltip already up rebuilds it.
local refreshed = false
_G.GameTooltip.RefreshData = function() refreshed = true end
_G.GameTooltip._shown = true
local shiftWatcher
for _, frame in ipairs(frames) do if frame._events and frame._events.MODIFIER_STATE_CHANGED then shiftWatcher = frame end end
shiftWatcher._scripts.OnEvent(shiftWatcher, "MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(refreshed, "pressing Shift refreshes the tooltip")
BagSectionsDB.tooltipCounts = false
lines = {}
_G._tooltipPostCall(GameTooltip, { id = 200 })
check(#lines == 0, "the setting turns counts off")
BagSectionsDB.tooltipCounts = true
_G._shiftDown = false
ns.Frame.Show()
-- Hovering the gold: the ruleset's total, and each character's gold with Shift.
local moneyHover = rawget(mainFrame, "MoneyHover")
check(moneyHover, "the bags' gold can be hovered")
local tipOwner, title
lines = {}
_G.GameTooltip.SetOwner = function(_, owner) tipOwner = owner; lines = {} end
_G.GameTooltip.GetOwner = function() return tipOwner end
_G.GameTooltip.IsShown = function() return tipOwner ~= nil end
local realSetTitle, realInstruction = _G.GameTooltip_SetTitle, _G.GameTooltip_AddInstructionLine
_G.GameTooltip_SetTitle = function(_, text) title = text end
_G.GameTooltip_AddInstructionLine = function(_, text) table.insert(lines, "hint:" .. text) end
BagSectionsDB.characters["Far-Elsewhere"] = { name = "Far", realm = "Elsewhere", money = 99999 }
moneyHover._scripts.OnEnter(moneyHover)
check(title == "Gold on Hardcore", "titled with the ruleset: " .. tostring(title))
check(lines[1] == "Total=24690", "the total of both characters here, not the other ruleset: " .. tostring(lines[1]))
check(lines[3] == "hint:<Hold Shift for details>", "with a hint to hold Shift")
_G._shiftDown = true
shiftWatcher._scripts.OnEvent(shiftWatcher, "MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(#lines == 3 and lines[1]:find("Alt.-=12345$") and lines[2]:find("Toby.-=12345$") and lines[3] == "Total=24690",
	"Shift lists each character, then the total: " .. table.concat(lines, " | "))
_G._shiftDown = false
moneyHover._scripts.OnLeave(moneyHover)
tipOwner = nil
_G.GameTooltip_SetTitle, _G.GameTooltip_AddInstructionLine = realSetTitle, realInstruction
BagSectionsDB.characters["Far-Elsewhere"] = nil
local altsButton = rawget(mainFrame, "AltsButton")
check(altsButton, "the bags have a button for other characters")
altsButton._scripts.OnClick(altsButton)
check(_G._menuEntries[ns.Alts.DisplayName(saved, true)], "it lists Toby")
check(not _G._menuEntries[ns.Alts.DisplayName(BagSectionsDB.characters["Alt-Hardcore"], true)], "but not yourself")
SlashCmdList.BAGSECTIONS("alts")
check(ns.AltFrame.IsShown() and ns.AltBankFrame.IsShown() and ns.AltFrame.GetCharacter() == "Toby-Hardcore", "/bs alts opens Toby's bags and bank together")
local altWindow
for _, frame in ipairs(frames) do if frame._name == "BagSectionsAltFrame" then altWindow = frame end end
check(rawget(altWindow, "Title")._text:find("Toby|r's bags", 1, true), "titled with whose bags they are")
check(not rawget(altWindow, "SortButton")._shown and not rawget(altWindow, "SearchBox")._shown, "no sorting or searching saved items")
local hdr
for _, frame in ipairs(frames) do
	if frame.group and frame.group.kind == "section" and frame.group.count > 0 and frame._shown and frame._parent and frame._parent._parent == altWindow then
		hdr = frame
	end
end
check(hdr and saved.sections.sections[1] and ns.Rules.GetSection(saved.sections, hdr.group.key), "Toby's items sit in Toby's sections")
_G._menuEntries = {}
hdr._scripts.OnClick(hdr, "RightButton")
check(next(_G._menuEntries) == nil, "section menus don't open: it's read only")
local rulesBefore = 0
for _ in pairs(saved.sections.rules.byItemID) do rulesBefore = rulesBefore + 1 end
C_Container.PickupContainerItem(0, 2)
hdr._scripts.OnReceiveDrag(hdr)
local rulesAfter = 0
for _ in pairs(saved.sections.rules.byItemID) do rulesAfter = rulesAfter + 1 end
check(rulesAfter == rulesBefore and cursor ~= nil, "dropping your own item on Toby's section does nothing")
ClearCursor()
-- The bank is a second column, docked to the left of the bags.
local altBank
for _, frame in ipairs(frames) do if frame._name == "BagSectionsAltBankFrame" then altBank = frame end end
check(rawget(altBank, "Title")._text:find("Toby|r's bank", 1, true), "next to it, Toby's bank")
local savedFree = 0
for _, tab in ipairs(saved.bank.tabs) do
	for slot = 1, tab.size do if not tab.items[slot] then savedFree = savedFree + 1 end end
end
check(rawget(altBank, "FreeSlots")._text:match("^(%d+) /") == tostring(savedFree), "with the bank's slots")
check(altBank._point and altBank._point[1] == "TOPRIGHT" and altBank._point[2] == altWindow and altBank._point[3] == "TOPLEFT", "docked to the left of the bags column")
-- Dragging the bank column moves the bags column (which saves where it is).
BagSectionsDB.altFrame = nil
altBank._scripts.OnDragStart(altBank)
altBank._scripts.OnDragStop(altBank)
check(BagSectionsDB.altFrame and BagSectionsDB.altBankFrameDocked == nil, "dragging either column moves both")
-- Closing either closes both.
ns.AltBankFrame.Hide()
check(not ns.AltFrame.IsShown(), "closing the bank column closes the bags column")
SlashCmdList.BAGSECTIONS("alts")
check(ns.AltFrame.IsShown() and ns.AltBankFrame.IsShown(), "both open again")
ns.AltFrame.Hide()
check(not ns.AltBankFrame.IsShown(), "and closing the bags column closes the bank column")
ns.AltFrame.ShowCharacter("Toby-Hardcore")
ns.Menu.OpenAltViewerMenu(rawget(altWindow, "MenuButton"))
check(_G._menuEntries["Character"] and not _G._menuEntries["Bank"], "the gear menu has no bags/bank switch any more")
check(_G._menuEntries["Forget all other characters"], "the gear menu can forget all other characters")
-- /bs alts reset: asks, then forgets everyone but you, stale copies included.
BagSectionsDB.characters["Alt-CAMWOW EU5 Realm 4 PvP"] = { name = "Alt", realm = "CAMWOW EU5 Realm 4 PvP", }
_G._lastPopup = nil
SlashCmdList.BAGSECTIONS("alts reset")
check(_G._lastPopup and _G._lastPopup.which == "BAGSECTIONS_CONFIRM" and BagSectionsDB.characters["Toby-Hardcore"], "/bs alts reset asks first")
_G._lastPopup.data.onAccept()
local left = {}
for key in pairs(BagSectionsDB.characters) do table.insert(left, key) end
check(#left == 1 and left[1] == "Alt-Hardcore" and BagSectionsDB.characters["Alt-Hardcore"].realm == "Hardcore", "then only you are left: " .. table.concat(left, ","))
check(not ns.AltFrame.IsShown(), "and the viewer closes")
_G._lastPopup = nil
SlashCmdList.BAGSECTIONS("alts reset")
check(_G._lastPopup == nil, "nothing to forget: no question")
BagSectionsDB.characters["Toby-Hardcore"] = saved
ns.AltFrame.ShowCharacter("Toby-Hardcore")
ns.Alts.Forget("Toby-Hardcore")
ns.AltFrame.CharacterForgotten("Toby-Hardcore")
check(BagSectionsDB.characters["Toby-Hardcore"] == nil and not ns.AltFrame.IsShown() and not ns.AltBankFrame.IsShown(), "forgetting the only alt closes the viewer")
ns.Alts.Forget("Alt-Hardcore")
check(BagSectionsDB.characters["Alt-Hardcore"], "you can't forget yourself")

SlashCmdList.BAGSECTIONS("help")
check(#printed > 0, "help printed")

realPrint("smoke test passed")
