-- Where the automatic groups (Reagents, Ammo, Keyring) sit among your sections, for the
-- "Move Reagents, Ammo and Keyring freely" setting. Pure logic: no WoW API calls, so it can
-- be unit tested outside the game.
--
-- db.order is the full display order: section ids, "rest" and the automatic groups'
-- keys. db.sections (with each section's `below` flag) stays the source of truth for the
-- sections; db.order only adds where the automatic groups go. Each automatic group keeps its
-- place in front of whatever followed it, so sections added, deleted or moved elsewhere
-- (semi-compact rows, profiles) don't drag it along. Until one is moved they're at the end,
-- as they are with the setting off.

local _, ns = ...

local Order = {}
ns.Order = Order

Order.REST = "rest"
-- In their default order, at the bottom.
Order.BUILTINS = { "reagent", "ammo", "keyring" }

local IS_BUILTIN = {}
for _, key in ipairs(Order.BUILTINS) do
	IS_BUILTIN[key] = true
end

function Order.IsBuiltin(key)
	return IS_BUILTIN[key] == true
end

-- Gathered bag reagents without a reagent bag take the reagent bag's place.
function Order.PlaceKey(key)
	if key == "bagreagent" then
		return "reagent"
	end
	return key
end

-- Sections above Rest, Rest, sections below Rest.
local function SectionKeys(db)
	local keys = {}
	for _, section in ipairs(db.sections) do
		if not section.below then
			table.insert(keys, section.id)
		end
	end
	table.insert(keys, Order.REST)
	for _, section in ipairs(db.sections) do
		if section.below then
			table.insert(keys, section.id)
		end
	end
	return keys
end

-- Rebuilds db.order from the section list, keeping each automatic group in front of the
-- section (or Rest) that followed it.
function Order.Sync(db)
	local base = SectionKeys(db)
	local inBase = {}
	for _, key in ipairs(base) do
		inBase[key] = true
	end

	local old = db.order or {}
	local before, atEnd, seen = {}, {}, {}
	for i, key in ipairs(old) do
		if IS_BUILTIN[key] and not seen[key] then
			seen[key] = true
			local anchor
			for j = i + 1, #old do
				if inBase[old[j]] then
					anchor = old[j]
					break
				end
			end
			if anchor then
				before[anchor] = before[anchor] or {}
				table.insert(before[anchor], key)
			else
				table.insert(atEnd, key)
			end
		end
	end
	for _, key in ipairs(Order.BUILTINS) do
		if not seen[key] then
			table.insert(atEnd, key)
		end
	end

	local order = {}
	for _, key in ipairs(base) do
		for _, builtin in ipairs(before[key] or {}) do
			table.insert(order, builtin)
		end
		table.insert(order, key)
	end
	for _, key in ipairs(atEnd) do
		table.insert(order, key)
	end
	db.order = order
	return order
end

-- The full display order (a fresh copy is safe to change and pass to Order.Apply).
function Order.Keys(db)
	local keys = {}
	for i, key in ipairs(Order.Sync(db)) do
		keys[i] = key
	end
	return keys
end

-- Takes `keys` (every key, Rest included) as the new order: sections follow it, and those
-- after Rest are marked below it.
function Order.Apply(db, keys)
	local byId = {}
	for _, section in ipairs(db.sections) do
		byId[section.id] = section
	end
	local sections, order, below, seen = {}, {}, false, {}
	for _, key in ipairs(keys) do
		if not seen[key] then
			seen[key] = true
			if key == Order.REST then
				below = true
				table.insert(order, key)
			elseif IS_BUILTIN[key] then
				table.insert(order, key)
			elseif byId[key] then
				byId[key].below = below
				table.insert(sections, byId[key])
				table.insert(order, key)
				byId[key] = nil
			end
		end
	end
	for _, section in ipairs(db.sections) do
		if byId[section.id] then
			table.insert(sections, section)
		end
	end
	db.sections = sections
	db.order = order
	Order.Sync(db)
end

local function IndexOf(list, key)
	for i, k in ipairs(list) do
		if k == key then
			return i
		end
	end
end

-- True if `key` is drawn after Rest.
function Order.IsBelow(db, key)
	local keys = Order.Sync(db)
	local index, rest = IndexOf(keys, key), IndexOf(keys, Order.REST)
	return index ~= nil and index > rest
end

-- delta is -1 (up) or 1 (down): swaps with the next group on the same side of Rest.
-- shown (optional): set of keys on screen; others (empty sections, a missing quiver) are
-- stepped over so moving always has a visible effect. Returns true if anything changed.
function Order.Move(db, key, delta, shown)
	local keys = Order.Keys(db)
	local from = IndexOf(keys, key)
	if not from or key == Order.REST then
		return false
	end
	local to = from + delta
	while keys[to] and keys[to] ~= Order.REST and shown and not shown[keys[to]] do
		to = to + delta
	end
	if not keys[to] or keys[to] == Order.REST then
		return false
	end
	table.remove(keys, from)
	table.insert(keys, to, key)
	Order.Apply(db, keys)
	return true
end

-- Moves `key` to the other side of Rest, next to it: just below Rest (below = true) or
-- just above it.
function Order.SetBelow(db, key, below)
	local keys = Order.Keys(db)
	local from = IndexOf(keys, key)
	if not from or key == Order.REST then
		return false
	end
	table.remove(keys, from)
	local rest = IndexOf(keys, Order.REST)
	table.insert(keys, below and rest + 1 or rest, key)
	Order.Apply(db, keys)
	return true
end
