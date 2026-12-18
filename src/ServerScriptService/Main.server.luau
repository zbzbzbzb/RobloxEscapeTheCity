--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Constants = require(ReplicatedStorage.Shared.Constants)
require(ReplicatedStorage.Remotes)

print(("[%s] server started with %d zones"):format(Constants.GAME_NAME, #Constants.ZONES))
