--!strict
-- Pure per-weapon ammo / cooldown / reload state. Time is passed in (seconds).

export type State = {
	config: any,
	ammo: number,
	reserve: number,
	lastFireTime: number?,
	reloading: boolean,
	reloadEnd: number,
}

local EPS = 1e-9

local WeaponState = {}

function WeaponState.new(config: any, reserve: number): State
	return {
		config = config,
		ammo = config.magSize,
		reserve = reserve,
		lastFireTime = nil,
		reloading = false,
		reloadEnd = 0,
	}
end

function WeaponState.canFire(s: State, now: number): (boolean, string)
	if s.reloading then
		return false, "reloading"
	end
	if s.config.class ~= "Melee" and s.ammo <= 0 then
		return false, "empty"
	end
	local last = s.lastFireTime
	if last ~= nil and now - last < 1 / s.config.fireRate - EPS then
		return false, "cooldown"
	end
	return true, ""
end

-- Consumes a round (none for melee) and records the time.
function WeaponState.fire(s: State, now: number): (boolean, string)
	local ok, why = WeaponState.canFire(s, now)
	if not ok then
		return false, why
	end
	s.lastFireTime = now
	if s.config.class ~= "Melee" then
		s.ammo -= 1
	end
	return true, ""
end

function WeaponState.startReload(s: State, now: number): (boolean, string)
	if s.config.class == "Melee" then
		return false, "melee"
	end
	if s.reloading then
		return false, "already_reloading"
	end
	if s.ammo >= s.config.magSize then
		return false, "full"
	end
	if s.reserve <= 0 then
		return false, "no_reserve"
	end
	s.reloading = true
	s.reloadEnd = now + s.config.reloadTime
	return true, ""
end

function WeaponState.finishReload(s: State, now: number): (boolean, string)
	if not s.reloading then
		return false, "not_reloading"
	end
	if now < s.reloadEnd - EPS then
		return false, "too_early"
	end
	local moved = math.min(s.config.magSize - s.ammo, s.reserve)
	s.ammo += moved
	s.reserve -= moved
	s.reloading = false
	return true, ""
end

-- Switching weapons or dying cancels a reload.
function WeaponState.cancelReload(s: State)
	s.reloading = false
end

return WeaponState
