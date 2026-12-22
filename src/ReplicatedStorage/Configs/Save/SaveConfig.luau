--!strict
-- DataStore save settings. Plain data, no Roblox services. Every decision lives in Shared/SaveRules (pure).
-- What persists and what resets is documented in the README section "Saving progress".
return {
	SCHEMA_VERSION = 2, -- v2 adds scrap + cosmetics; bump when the record layout changes; SaveRules.migrate upgrades older records
	STORE_NAME = "EscapeTheCityProgress",
	KEY_PREFIX = "Player_", -- key = KEY_PREFIX .. UserId

	RETRY_ATTEMPTS = 5, -- UpdateAsync tries per save/load before giving up
	RETRY_BASE_SECONDS = 1, -- wait before the 2nd try; doubles each time
	RETRY_MAX_SECONDS = 16, -- cap for one wait

	LOCK_TIMEOUT_SECONDS = 30 * 60, -- a lock older than this is stale and may be taken over
	LOCK_REFRESH_SECONDS = 5 * 60, -- (informational) every autosave refreshes our lock time
	AUTOSAVE_SECONDS = 120,
	SHUTDOWN_WAIT_SECONDS = 25, -- BindToClose waits at most this long for the final saves (Roblox allows ~30)

	MAX_STASH_SIZE_PASS = 24, -- stash slots for owners of the Bigger Stash pass (16 + 8, see Shared/GamePassRules); never above this
	MAX_STASH_SIZE = 16, -- slots; equals SafehouseConfig.STASH_SLOTS (checked by tests/SaveData.spec)
	MAX_STAT = 1000000000, -- upper clamp for every lifetime counter
	MAX_ZONE_INDEX = 6, -- Constants.ZONES has 6 entries (Downtown .. Gate)
	FALLBACK_CHECKPOINT = "DowntownSpawn",
	DEFAULT_TUTORIAL_DONE = false, -- optional record field tutorialDone; records without it load as this (no version bump)
} :: any
