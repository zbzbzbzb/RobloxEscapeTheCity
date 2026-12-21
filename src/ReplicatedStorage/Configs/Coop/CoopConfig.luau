--!strict
-- Co-op settings. Plain data only.
local MAX_PLAYERS = 8

return {
	-- Server size. 8 sits inside the suggested 4-12 range. Reason: the city is large but monsters are capped
	-- (SpawnConfig.MAX_PER_SERVER 80, scaled up by co-op), every NPC runs pathfinding on the server, and cars
	-- seat 4-5, so 8 fills two cars. 12 would push the server cap and Humanoid count too far; 4 feels empty for
	-- a city this size. Set the same number as MaxPlayers in Game Settings (Studio cannot be set from code).
	MAX_PLAYERS = MAX_PLAYERS,

	-- Scaling by the number of players fighting together (players in the same zone).
	-- mult(n) = 1 + PER_EXTRA_PLAYER * (n - 1), n clamped to 1..MAX_PLAYERS.
	COUNT_PER_EXTRA_PLAYER = 0.2, -- monster batch size and per-player/server caps
	HARD_MONSTER_CAP = 150, -- the scaled server cap never exceeds this (server load)
	HP_PER_EXTRA_PLAYER = 0.25, -- monster max hp

	PARTY = {
		MAX_SIZE = MAX_PLAYERS, -- party members, leader included (a whole server can be one party)
		INVITE_TIMEOUT = 30, -- seconds an invite stays open
		TELEPORT_COOLDOWN = 20, -- seconds between 'join teammate' teleports
		JOIN_COOLDOWN = 10, -- seconds after leaving before joining/inviting again
	},
}
