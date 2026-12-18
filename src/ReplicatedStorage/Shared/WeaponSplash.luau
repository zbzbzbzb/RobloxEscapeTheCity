--!strict
-- Pure splash planning. Takes the parts found near an explosion and decides which models get hit, once each.
-- Damage arithmetic itself stays in WeaponDamage.

export type Candidate = { model: any, distance: number }
export type Target = { model: any, distance: number }

local WeaponSplash = {}

-- candidates: one entry per part found in the blast sphere (a model can appear many times).
-- Returns one entry per model (its nearest part), never the shooter, never beyond radius, nearest first.
function WeaponSplash.plan(candidates: { Candidate }, shooterModel: any, radius: number): { Target }
	if type(radius) ~= "number" or radius ~= radius or radius <= 0 then
		return {}
	end
	local best: { [any]: number } = {}
	local order: { any } = {}
	for _, c in ipairs(candidates) do
		local d = c.distance
		if c.model ~= nil and c.model ~= shooterModel and d == d and d <= radius then
			local prev = best[c.model]
			if prev == nil then
				table.insert(order, c.model)
				best[c.model] = d
			elseif d < prev then
				best[c.model] = d
			end
		end
	end
	local out: { Target } = {}
	for _, m in ipairs(order) do
		table.insert(out, { model = m, distance = best[m] })
	end
	table.sort(out, function(a, b)
		return a.distance < b.distance
	end)
	return out
end

return WeaponSplash
