--!strict
-- Returns named RemoteEvents, creating them on the server if missing.
local RunService = game:GetService("RunService")

local NAMES = {
	"ZoneChanged",
	"DamageDealt",
	"PhaseChanged",
	"UseHealingItem",
	"HealingStarted",
	"HealingFinished",
	"HealingCancelled",
	"HealthChanged",
	"PlayerDowned",
	"ReviveRequest",
	"RequestFireWeapon",
	"RequestReloadWeapon",
	"WeaponFired",
	"AmmoChanged",
	"SuperWeaponNotice",
	"BossState",
	"GameWon",
	"VehicleState",
	"RequestExitVehicle",
	"EquipSlot",
	"MoveSlot",
	"DropSlot",
	"InventoryChanged",
	"OpenGateKeypad",
	"SubmitGateCode",
	"OpenSafehouse",
	"SafehouseNotice",
	"StashChanged",
	"StashDeposit",
	"StashWithdraw",
	"TraderBuy",
	"ScrapChanged",
	"TutorialUpdate",
	"RequestSkipTutorial",
	"TutorialSkip",
	"TutorialStart",
	"PartyInvite",
	"PartyRespond",
	"PartyLeave",
	"PartyUpdate",
	"PartyJoin",
	"CosmeticBuyRobux",
	"CosmeticBuyScrap",
	"CosmeticEquip",
	"CosmeticUnequip",
	"CosmeticNotice",
	"PromptGamePassPurchase",
	"FastTravel",
	"NavUpdate",
	"RequestNavMap",
	"HintShown",
}

local container = script
local remotes: { [string]: RemoteEvent } = {}

for _, name in NAMES do
	local ev = container:FindFirstChild(name)
	if not ev and RunService:IsServer() then
		ev = Instance.new("RemoteEvent")
		ev.Name = name
		ev.Parent = container
	elseif not ev then
		ev = container:WaitForChild(name)
	end
	remotes[name] = ev :: RemoteEvent
end

return remotes
