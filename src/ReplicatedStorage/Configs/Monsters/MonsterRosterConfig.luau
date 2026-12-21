--!strict
-- Zone 1-3 night monster roster. Plain data only. Keyed by CombatBalanceConfig.MONSTERS ids.
-- Stats (hp, speed, range) are NOT here: they live in CombatBalanceConfig / MonsterAiConfig.
-- All rbxassetid://0 values are PLACEHOLDERS. TODO[HUMAN]: real models, animations and sounds.
-- model.template = name of the Model in ServerStorage/MonsterTemplates; size/colour build a block rig until art exists.
-- loot entry: { kind = "weapon" | "ammo", item = id, chance = 0-1, qtyMin, qtyMax }. Each entry is rolled on its own.
local P = "rbxassetid://0"
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")

local function anims(extra: { [string]: string }?): { [string]: string }
	local a = { idle = P, walk = P, run = P, attack = P, death = P }
	if extra then
		for k, v in extra do
			a[k] = v
		end
	end
	return a
end

-- Sound ids live in Configs/Atmosphere/AtmosphereConfig (the only place with sound ids).
local function sounds(id: string): { [string]: string }
	local e = AtmosphereConfig.MONSTERS[id] or AtmosphereConfig.MONSTER_FALLBACK
	return { idle = e.idle, aggro = e.aggro, attack = e.attack, hurt = e.hurt, death = e.death }
end

return {
	Downtown_Shambler = {
		displayName = "Shambler",
		model = { template = "Shambler", size = { 2, 5.5, 1.5 }, color = { 120, 140, 110 } },
		animations = anims(),
		sounds = sounds("Downtown_Shambler"),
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
		sounds = sounds("Suburbs_Runner"),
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
		sounds = sounds("Suburbs_Crawler"),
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
		sounds = sounds("Industrial_Brute"),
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
		sounds = sounds("Industrial_Spitter"),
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

	-- ===== The Wastes (always-on). nightBuff multiplies hp / attack damage / speed in the "night" phase only. =====
	Wastes_Ghoul = {
		displayName = "Ghoul",
		model = { template = "Ghoul", size = { 2.2, 5.5, 1.6 }, color = { 110, 120, 80 } },
		animations = anims(),
		sounds = sounds("Wastes_Ghoul"),
		special = {},
		nightBuff = { hp = 1.2, damage = 1.15, speed = 1.1 },
		loot = {
			{ kind = "ammo", item = "RifleAmmo", chance = 0.5, qtyMin = 6, qtyMax = 14 },
			{ kind = "weapon", item = "Rifle", chance = 0.05, qtyMin = 1, qtyMax = 1 },
		},
	},
	Wastes_Stalker = {
		displayName = "Stalker",
		model = { template = "Stalker", size = { 1.8, 6, 1.3 }, color = { 60, 70, 75 } },
		animations = anims({ cloak = P, reveal = P }),
		sounds = sounds("Wastes_Stalker"),
		special = {
			hiddenTransparency = 0.95, -- while hidden
			revealRadius = 14, -- becomes visible when a player is this close
			revealDuration = 3, -- seconds visible after it attacks or is hurt
			ambushMultiplier = 2, -- damage multiplier for an attack made while hidden
		},
		nightBuff = { hp = 1.3, damage = 1.25, speed = 1.15 },
		loot = {
			{ kind = "ammo", item = "SniperAmmo", chance = 0.4, qtyMin = 2, qtyMax = 6 },
			{ kind = "weapon", item = "Sniper", chance = 0.06, qtyMin = 1, qtyMax = 1 },
			{ kind = "weapon", item = "LMG", chance = 0.03, qtyMin = 1, qtyMax = 1 },
		},
	},
	Wastes_Howler = {
		displayName = "Howler",
		model = { template = "Howler", size = { 2, 5.2, 1.5 }, color = { 150, 110, 70 } },
		animations = anims({ howl = P }),
		sounds = sounds("Wastes_Howler"),
		special = {
			callRadius = 45, -- reinforcements appear within this distance of the Howler
			callCount = 2, -- monsters per howl
			callCooldown = 20, -- seconds between howls
			maxCalled = 4, -- live called monsters per Howler
			callIds = { "Wastes_Ghoul", "Wastes_MutantHound" },
		},
		nightBuff = { hp = 1.2, damage = 1.15, speed = 1.1 },
		loot = {
			{ kind = "ammo", item = "RifleAmmo", chance = 0.5, qtyMin = 8, qtyMax = 18 },
			{ kind = "weapon", item = "LMG", chance = 0.04, qtyMin = 1, qtyMax = 1 },
		},
	},
	Wastes_MutantHound = {
		displayName = "Mutant Hound",
		model = { template = "MutantHound", size = { 1.8, 2.6, 4 }, color = { 90, 60, 50 } },
		animations = anims(),
		sounds = sounds("Wastes_MutantHound"),
		special = {
			vehicleChaseSpeed = 34, -- studs/s while the target sits in a vehicle seat
			seatedPriority = 60, -- a seated target within this distance beats a nearer one on foot
		},
		nightBuff = { hp = 1.2, damage = 1.15, speed = 1.12 },
		loot = {
			{ kind = "ammo", item = "PistolAmmo", chance = 0.4, qtyMin = 6, qtyMax = 14 },
			{ kind = "weapon", item = "Rifle", chance = 0.05, qtyMin = 1, qtyMax = 1 },
		},
	},
	Wastes_Wraith = {
		displayName = "Night Wraith",
		model = { template = "Wraith", size = { 2, 6.5, 1.4 }, color = { 40, 30, 60 } },
		animations = anims(),
		sounds = sounds("Wastes_Wraith"),
		special = {},
		nightBuff = { hp = 1.2, damage = 1.15, speed = 1.1 },
		loot = {
			{ kind = "ammo", item = "RifleAmmo", chance = 0.6, qtyMin = 10, qtyMax = 24 },
			{ kind = "weapon", item = "LMG", chance = 0.08, qtyMin = 1, qtyMax = 1 },
			{ kind = "weapon", item = "Sniper", chance = 0.05, qtyMin = 1, qtyMax = 1 },
		},
	},

	-- ===== Dead Zone elites (all phases, no night buff). Super weapons needed; see CombatBalanceConfig for armour rules. =====
	DeadZone_Juggernaut = {
		displayName = "Juggernaut",
		model = { template = "Juggernaut", size = { 5, 10, 3.5 }, color = { 70, 70, 80 } },
		animations = anims({ slam = P }),
		sounds = sounds("DeadZone_Juggernaut"),
		special = {
			knockbackForce = 55, -- must match MonsterAiConfig.knockback
			-- Back hits / vehicle rams use backMultiplier / ramMultiplier from CombatBalanceConfig.
		},
		loot = {
			{ kind = "ammo", item = "EnergyCells", chance = 0.7, qtyMin = 10, qtyMax = 25 },
			{ kind = "weapon", item = "Flamethrower", chance = 0.1, qtyMin = 1, qtyMax = 1 },
			{ kind = "weapon", item = "GrenadeLauncher", chance = 0.1, qtyMin = 1, qtyMax = 1 },
		},
	},
	DeadZone_Wraith = {
		displayName = "Dead Zone Wraith",
		model = { template = "DeadZoneWraith", size = { 2, 7, 1.4 }, color = { 120, 200, 255 } },
		animations = anims({ blink = P }),
		sounds = sounds("DeadZone_Wraith"),
		special = {
			teleportCooldown = 6, -- seconds between blinks
			teleportMinDistance = 15, -- only blinks when the target is farther than this
			teleportMaxDistance = 60, -- blink range
			teleportBehind = 4, -- lands this many studs behind the target
		},
		loot = {
			{ kind = "ammo", item = "EnergyCells", chance = 0.8, qtyMin = 12, qtyMax = 30 },
			{ kind = "weapon", item = "Flamethrower", chance = 0.08, qtyMin = 1, qtyMax = 1 },
		},
	},
	DeadZone_HiveMother = {
		displayName = "Hive Mother",
		model = { template = "HiveMother", size = { 6, 8, 6 }, color = { 110, 160, 60 } },
		animations = anims({ spawn = P }),
		sounds = sounds("DeadZone_HiveMother"),
		special = {
			minionId = "DeadZone_Hiveling",
			spawnCount = 3, -- hivelings per brood
			spawnCooldown = 12, -- seconds between broods
			maxLive = 8, -- live hivelings per Hive Mother (hard cap)
			spawnRadius = 14, -- studs around the mother
		},
		loot = {
			{ kind = "ammo", item = "EnergyCells", chance = 0.9, qtyMin = 15, qtyMax = 35 },
			{ kind = "weapon", item = "GrenadeLauncher", chance = 0.12, qtyMin = 1, qtyMax = 1 },
		},
	},
	DeadZone_Hiveling = {
		displayName = "Hiveling",
		model = { template = "Hiveling", size = { 1.2, 2, 1.8 }, color = { 150, 190, 90 } },
		animations = anims(),
		sounds = sounds("DeadZone_Hiveling"),
		special = { summonedOnly = true },
		loot = {
			{ kind = "ammo", item = "RifleAmmo", chance = 0.2, qtyMin = 2, qtyMax = 6 },
		},
	},
}
