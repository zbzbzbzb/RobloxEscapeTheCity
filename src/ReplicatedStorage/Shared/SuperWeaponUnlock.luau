--!strict
-- Pure rules for obtaining super weapons: keycards, switch puzzle, boss-drop eligibility, crafting.
-- SuperWeaponService owns the Instances and player state; every decision is made here. No Roblox globals.

export type Counts = { [string]: number }

local SuperWeaponUnlock = {}

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v
end

-- Shared gate for every prompt: (true, "") or (false, reason). `alreadyHas` stops double grants.
function SuperWeaponUnlock.canClaim(distance: any, range: any, alive: any, downed: any, alreadyHas: any): (boolean, string)
	if not isNumber(distance) or not isNumber(range) then
		return false, "bad distance"
	end
	if alive ~= true or downed == true then
		return false, "not alive"
	end
	if alreadyHas == true then
		return false, "already owned"
	end
	if distance > range then
		return false, "too far"
	end
	return true, ""
end

-- Bunker: the player must hold every required key. `keys` = { [keyName] = true }.
function SuperWeaponUnlock.hasKeys(keys: any, required: any): (boolean, string?)
	if type(required) ~= "table" then
		return false, nil
	end
	for _, name in ipairs(required) do
		if type(keys) ~= "table" or keys[name] ~= true then
			return false, tostring(name)
		end
	end
	return true, nil
end

-- Puzzle: progress = how many correct switches in a row so far (0..#solution).
-- Returns (newProgress, result): "progress", "solved" or "reset". An unknown switch name always resets to 0.
-- A wrong switch resets to 0, unless it equals the first switch of the solution (then progress = 1).
function SuperWeaponUnlock.advancePuzzle(progress: any, solution: any, input: any): (number, string)
	if type(solution) ~= "table" or #solution == 0 or type(input) ~= "string" then
		return 0, "reset"
	end
	local p = if isNumber(progress) and progress >= 0 and progress < #solution then math.floor(progress) else 0
	if solution[p + 1] == input then
		if p + 1 == #solution then
			return 0, "solved"
		end
		return p + 1, "progress"
	end
	if solution[1] == input then
		return 1, "reset"
	end
	return 0, "reset"
end

-- Boss drop: ids (sorted) of players who dealt >= minShare of the total damage. Co-op friendly; no loot stealing.
function SuperWeaponUnlock.bossDropRecipients(damageById: any, minShare: any): { any }
	local out: { any } = {}
	if type(damageById) ~= "table" or not isNumber(minShare) then
		return out
	end
	local total = 0
	for _, d in pairs(damageById) do
		if isNumber(d) and d > 0 then
			total += d
		end
	end
	if total <= 0 then
		return out
	end
	for id, d in pairs(damageById) do
		if isNumber(d) and d > 0 and d / total >= minShare then
			table.insert(out, id)
		end
	end
	table.sort(out, function(a: any, b: any)
		return tostring(a) < tostring(b)
	end)
	return out
end

-- Crafting: `parts` = { [name] = count }, `recipe` = { [name] = needed }. Returns (true, nil) or (false, missingName).
function SuperWeaponUnlock.canCraft(parts: any, recipe: any): (boolean, string?)
	if type(recipe) ~= "table" or next(recipe) == nil then
		return false, nil
	end
	local names: { string } = {}
	for name in pairs(recipe) do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local have = if type(parts) == "table" and isNumber(parts[name]) then parts[name] else 0
		if have < recipe[name] then
			return false, name
		end
	end
	return true, nil
end

-- A new parts table with the recipe consumed, or nil if the player cannot craft it. The input is not changed.
function SuperWeaponUnlock.craft(parts: any, recipe: any): Counts?
	if not SuperWeaponUnlock.canCraft(parts, recipe) then
		return nil
	end
	local out: Counts = {}
	for name, n in pairs(parts) do
		out[name] = n
	end
	for name, need in pairs(recipe) do
		out[name] = out[name] - need
	end
	return out
end

return SuperWeaponUnlock
