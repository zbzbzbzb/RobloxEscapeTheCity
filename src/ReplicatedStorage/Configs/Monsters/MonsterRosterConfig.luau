--!strict
-- Zone 1-3 night monster roster. Plain data only. Keyed by CombatBalanceConfig.MONSTERS ids.
-- Stats (hp, speed, range) are NOT here: they live in CombatBalanceConfig / MonsterAiConfig.
-- All rbxassetid://0 values are PLACEHOLDERS. TODO[HUMAN]: real models, animations and sounds.
-- model.template = name of the Model in ServerStorage/MonsterTemplates; size/colour build a block rig until art exists.
-- loot entry: { kind = "weapon" | "ammo", item = id, chance = 0-1, qtyMin, qtyMax }. Each entry is rolled on its own.
local P = "rbxassetid://0"

local function anims(extra: { [string]: string }?): { [string]: string }
	local a = { idle = P, walk = P, run = P, attack = P, death = P }
	if extra then
		for k, v in extra do
			a[k] = v
		end
	end
	return a
end

local function sounds(): { [string]: string }
	return { idle = P, aggro = P, attack = P, hurt = P, death = P }
end

return {
	Downtown_Shambler = {
		displayName = "Shambler",
		model = { template = "Shambler", size = { 2, 5.5, 1.5 }, color = { 120, 140, 110 } },
		animations = anims(),
		sounds = sounds(),
		special = {},
		loot = {
			{ kind = "ammo", item = "PistolAmmo", chance = 0.5, qtyMin = 4, qtyMax = 10 },
			{ kind = "weapon", item = "Bat", chance = 0.05, qtyMin = 1, qtyMax = 1 },
		},
	},
	Suburbs_Runner = {
		displayName = "Runner",
		model = { template = "Runner", size = { 1.8, 5, 1.3 }, color = { 170, 90, 80 } },
		animations = anims(),
		sounds = sounds(),
		special = {},
		loot = {
			{ kind = "ammo", item = "PistolAmmo", chance = 0.5, qtyMin = 5, qtyMax = 12 },
			{ kind = "weapon", item = "Knife", chance = 0.06, qtyMin = 1, qtyMax = 1 },
		},
	},
	Suburbs_Crawler = {
		displayName = "Crawler",
		model = { template = "Crawler", size = { 2.5, 1.8, 4 }, color = { 90, 70, 100 } },
		animations = anims({ hide = P, emerge = P }),
		sounds = sounds(),
		special = {
			hideTag = "CarCover", -- CollectionService tag on parts (cars) it may hide under
			ambushRadius = 12, -- emerges when a player comes this close
		},
		loot = {
			{ kind = "ammo", item = "PistolAmmo", chance = 0.45, qtyMin = 4, qtyMax = 10 },
			{ kind = "ammo", item = "Shells", chance = 0.3, qtyMin = 2, qtyMax = 5 },
			{ kind = "weapon", item = "Revolver", chance = 0.04, qtyMin = 1, qtyMax = 1 },
		},
	},
	Industrial_Brute = {
		displayName = "Brute",
		model = { template = "Brute", size = { 3.5, 7.5, 2.5 }, color = { 100, 100, 110 } },
		animations = anims(),
		sounds = sounds(),
		special = {
			knockbackForce = 40, -- studs/s impulse on hit; matches MonsterAiConfig knockback
		},
		loot = {
			{ kind = "ammo", item = "RifleAmmo", chance = 0.6, qtyMin = 8, qtyMax = 20 },
			{ kind = "ammo", item = "Shells", chance = 0.4, qtyMin = 3, qtyMax = 8 },
			{ kind = "weapon", item = "Shotgun", chance = 0.08, qtyMin = 1, qtyMax = 1 },
		},
	},
	Industrial_Spitter = {
		displayName = "Spitter",
		model = { template = "Spitter", size = { 2, 5.5, 1.6 }, color = { 110, 190, 60 } },
		animations = anims({ spit = P }),
		sounds = sounds(),
		special = {
			projectileRange = 40, -- studs; must be >= attackRange (28)
			projectileSpeed = 60, -- studs/s
			acidDamage = 10, -- direct hit
			puddleDps = 4, -- damage per second while standing in the puddle
			puddleDuration = 5, -- seconds
			puddleRadius = 5, -- studs
		},
		loot = {
			{ kind = "ammo", item = "RifleAmmo", chance = 0.5, qtyMin = 6, qtyMax = 15 },
			{ kind = "ammo", item = "SniperAmmo", chance = 0.2, qtyMin = 2, qtyMax = 5 },
			{ kind = "weapon", item = "SMG", chance = 0.05, qtyMin = 1, qtyMax = 1 },
		},
	},
}
