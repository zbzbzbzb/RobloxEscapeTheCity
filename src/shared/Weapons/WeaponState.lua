-- Pure per-player weapon state machine. Time is passed in (seconds); no clocks used.
local WeaponState = {}
WeaponState.__index = WeaponState

-- config: a WeaponConfig entry. reserve: spare rounds (default 0).
function WeaponState.new(config, reserve)
	return setmetatable({
		config = config,
		ammo = config.magSize,
		reserve = reserve or 0,
		lastFireTime = nil,
		reloading = false,
		reloadEnd = nil,
	}, WeaponState)
end

function WeaponState:isMelee()
	return self.config.class == "melee"
end

-- Returns true, or false + reason.
function WeaponState:canFire(now)
	if self.reloading then
		return false, "reloading"
	end
	if not self:isMelee() and self.ammo <= 0 then
		return false, "empty"
	end
	if self.lastFireTime ~= nil and now - self.lastFireTime < 1 / self.config.fireRate - 1e-9 then
		return false, "cooldown"
	end
	return true
end

-- Consumes one round (none for melee) and records the shot time.
function WeaponState:fire(now)
	local ok, why = self:canFire(now)
	if not ok then
		return false, why
	end
	self.lastFireTime = now
	if not self:isMelee() then
		self.ammo = self.ammo - 1
	end
	return true
end

-- reserve (optional) overrides the spare-round count. Returns true, or false + reason.
function WeaponState:startReload(now, reserve)
	if reserve ~= nil then
		self.reserve = reserve
	end
	if self:isMelee() then return false, "melee" end
	if self.reloading then return false, "already_reloading" end
	if self.ammo >= self.config.magSize then return false, "full" end
	if self.reserve <= 0 then return false, "no_reserve" end
	self.reloading = true
	self.reloadEnd = now + self.config.reloadTime
	return true
end

-- Completes the reload if its time has elapsed.
-- Returns true, newReserve  or  false, reason.
function WeaponState:finishReload(now)
	if not self.reloading then
		return false, "not_reloading"
	end
	if now < self.reloadEnd - 1e-9 then
		return false, "too_early"
	end
	local need = self.config.magSize - self.ammo
	local moved = math.min(need, self.reserve)
	self.ammo = self.ammo + moved
	self.reserve = self.reserve - moved
	self.reloading = false
	self.reloadEnd = nil
	return true, self.reserve
end

-- Switching weapons cancels a reload in progress.
function WeaponState:cancelReload()
	self.reloading = false
	self.reloadEnd = nil
end

return WeaponState
