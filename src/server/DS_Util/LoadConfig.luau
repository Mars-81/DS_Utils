-- Shared configuration loader for DS_Utils modules.
-- Uses Config.luau when present, otherwise falls back to ConfigService:GetConfigAsync().

export type Datastore = {
	Name: string,
	RetryOnFailure: boolean?,
	CacheResults: boolean?,
	CacheTime: number?,
	LockKey: boolean?,
}

local function loadConfig()
	local configModule = script.Parent:FindFirstChild("Config")
	if configModule and configModule:IsA("ModuleScript") then
		return require(configModule)
	end

	local ConfigService = game:GetService("ConfigService")
	local ok, snapshot = pcall(function()
		return ConfigService:GetConfigAsync()
	end)
	if not ok or snapshot == nil then
		error("Config module not found and ConfigService:GetConfigAsync() failed: " .. tostring(snapshot))
	end

	local dataStores = snapshot:GetValue("DataStores")
	if typeof(dataStores) ~= "table" then
		error("ConfigService config is missing a valid 'DataStores' table.")
	end

	local rawCache = snapshot:GetValue("Cache")
	local rawError = snapshot:GetValue("Error")
	local rawGeneral = snapshot:GetValue("General")
	local general = if typeof(rawGeneral) == "table" then rawGeneral else {}

	return {
		DataStores = dataStores,
		Cache = if typeof(rawCache) == "table" then rawCache else {},
		Error = if typeof(rawError) == "table" then rawError else {},
		General = {
			export = if typeof(general.export) == "table" then general.export else {},
			Retry = if typeof(general.Retry) == "table" then general.Retry else {},
			SessionLock = if typeof(general.SessionLock) == "table" then general.SessionLock else {},
		},
	}
end

return loadConfig()
