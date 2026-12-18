local Config = require(script.Parent.Config)
local Cache = require(script.Parent.Cache)
local SessionLock = require(script.Parent.SessionLock)
local Error = require(script.Parent.Error)
local Store = require(script.Parent.Store)

local DS_Utils = {}

if not Config then 
	local ConfigService = game:GetService("ConfigService")
	Config = ConfigService:GetConfig("DS_Utils")
	type Datastore = {
		name: string,
		retryOnFailure: boolean?,
		cacheResults: boolean?,
		cacheTime: number?,
	}
    if Config == nil then
        error("Config is nil. Please ensure that the Config module or service is properly set up.")
    end
	local DataStores:DataStore = Config:GetValue("DataStores")
	local GeneralCon = Config:GetValue("General").Retry

	Config = {
		DataStores = DataStores,
		General = GeneralCon,
	}
end

local function PlayerKeyLookup(Name:string):(number | boolean)
    if game.Players:FindFirstChild(Name) then
        return game.Players[Name].UserId
    else
        local PService = game:GetService("Players")
        local sucess, userID = pcall(function()
            return PService:GetUserIdFromNameAsync(Name)
        end)
        if sucess then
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
