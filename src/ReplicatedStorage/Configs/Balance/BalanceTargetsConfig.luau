--!strict
-- Balance targets: what the numbers in the other Configs are tuned TO. Nothing in the game reads these;
-- Shared/BalanceSim + tests/Balance.spec.luau check the tuned values against them. Plain data only.
-- "Survival" = seconds a 100-hp player with the zone's armour lasts against the zone's steady spawn pressure
-- (see BalanceSimConfig for the player assumptions). It is a numbers model, NOT a play-through.
return {
	-- Downtown: easy.
	DOWNTOWN_DAY_SPAWNS = 0, -- no spawns by day
	DOWNTOWN_PISTOL_MAX_TTK = 3, -- seconds for a Common pistol to kill an average night Shambler
	DOWNTOWN_NIGHT_MIN_SURVIVAL = 120, -- seconds

	-- Minimum survival seconds per zone at night (strictly falling by zone).
	MIN_NIGHT_SURVIVAL = { Downtown = 120, Suburbs = 30, Industrial = 18, Wastes = 6, DeadZone = 3 } :: { [string]: number },
	WASTES_DAY_MIN_SURVIVAL = 12,

	-- Zone-to-zone step (same phase, best weapon): each zone is at least this many times the one before it.
	MIN_STEP_TTK = 1.15,
	MIN_STEP_PRESSURE = 1.05,
	MIN_STEP_DANGER = 1.3,

	-- Wastes: night is clearly worse than day.
	WASTES_NIGHT_DANGER_MULT = 1.5, -- night danger >= day danger * this
	WASTES_NIGHT_TTK_MULT = 1.15,

	-- Dead Zone elites: a Legendary weapon does at most this share of full damage, Super does all of it.
	DEADZONE_MAX_LEGENDARY_SHARE = 0.10,
	DEADZONE_SUPER_SHARE = 1.0,
	DEADZONE_SUPER_MIN_TTK = 8, -- super weapons work but are not trivial (seconds per elite)
	DEADZONE_SUPER_MAX_TTK = 30,

	-- Warden (best super weapon, 1 and 4 players): beatable, slow, dangerous.
	WARDEN_SUPER_MIN_SECONDS = 90,
	WARDEN_SUPER_MAX_SECONDS = 240,
	WARDEN_LEGENDARY_MIN_MULT = 5, -- Legendary-assisted kill takes at least this many times longer (INF = cannot kill)
	WARDEN_MIN_SURVIVAL = { [1] = 6, [2] = 2.5, [3] = 4 } :: { [number]: number }, -- by boss phase, seconds

	-- Loot: odds of Rare-or-better weapon per roll rise zone by zone; Super is never rolled.
	LOOT_MIN_STEP = 0.05,
	LOOT_SUPER_ODDS = 0,
	-- Map 2 (more loot spots): Downtown/Suburbs gear (weapon+armour+medkit) and items per hour at full clearing may grow
	-- at most this many times over the old region loot (BalanceSim.lootSupply).
	LOOT_MAX_SUPPLY_GROWTH = 2.0,
}
