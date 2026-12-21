--!strict
-- Tunable health, armour, healing, respawn and downed values. Plain data, no behaviour.
export type HealingItem = { heal: number, useTime: number }

local Config = {
	MAX_HEALTH = 100,
	MAX_ARMOUR = 100,

	-- Whitelist for UseHealingItem. Keys are the only item names the server accepts.
	-- useTime = seconds the player must stay undamaged for the heal to land.
	HEALING_ITEMS = {
		Bandage = { heal = 25, useTime = 2 },
		Medkit = { heal = 75, useTime = 5 },
	} :: { [string]: HealingItem },
	REQUEST_MIN_INTERVAL = 0.25, -- per-player rate limit on UseHealingItem / ReviveRequest
	HEAL_COOLDOWN = 1, -- seconds after a heal finishes/cancels before the next one can start

	RESPAWN_DELAY = 5, -- seconds between death and respawn (Players.RespawnTime)
	-- "keep": a dead player keeps their loot. "drop" is not implemented (no inventory yet).
	LOOT_ON_DEATH = "keep",
	FALLBACK_SPAWN = "DowntownSpawn", -- used when the player has no LastCheckpoint
	CHECKPOINT_TAG = "Checkpoint",

	DOWNED = {
		ENABLED = true, -- needs at least one other living, non-downed player
		BLEEDOUT_SECONDS = 30, -- downed -> dead if nobody revives in time
		REVIVE_SECONDS = 4, -- hold time on the revive prompt
		REVIVE_RANGE = 8, -- studs
		REVIVE_HEALTH = 30, -- health after being revived
		DOWNED_HEALTH = 1, -- humanoid health while downed
		DOWNED_WALK_SPEED = 0,
	},
}

return Config
