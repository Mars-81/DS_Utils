local Config = require(script.Parent.LoadConfig)
local Cache = require(script.Parent.Cache)
local SessionLock = require(script.Parent.SessionLock)
local Error = require(script.Parent.Error)
local Store = require(script.Parent.Store)

local Players = game:GetService("Players")

local DS_Utils = {}

local function PlayerKeyLookup(Name: string): number | boolean
	local player = Players:FindFirstChild(Name)
	if player and player:IsA("Player") then
		return player.UserId
	else
		local success, userID = pcall(function()
			return Players:GetUserIdFromNameAsync(Name)
		end)
		if success then
			return userID
		else
			return false
		end
	end
end

DS_Utils.GetKey = function() end

DS_Utils.SaveKey = function() end

DS_Utils.RemoveKey = function() end

DS_Utils.GetManyKeyData = function() end

DS_Utils.IncrementKey = function() end

DS_Utils.GetLog = function() end

return DS_Utils
