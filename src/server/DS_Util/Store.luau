local DataStoreService = game:GetService("DataStoreService")
local Config = require(script.Parent.LoadConfig)
local Store = {}

-- while the code above the below note was written to me this is the most
-- likely place for the entire thing to just be wrong | < oh yea it is, this is probably hella wrong but it should be aight apart from the urinary operators now?
-- also pretty sure some of the calls are just wrong | < may have fixed this
-- also metadata specific stuff just isnt implemented, its all or nothing | < may have fixed this
-- also this should ideally be able to have datastore options passed in but like for later idk?

Store.Get = function(storeName: string, key: string | number, dataType: "Value" | "Meta" | "All"): (any, string?)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return nil, "DataStore configuration not found for '" .. tostring(storeName) .. "'"
	end
	if key == nil then
		return nil, "Key cannot be nil"
	end

	local mode = dataType or "All"
	if mode ~= "All" and mode ~= "Value" and mode ~= "Meta" then
		return nil, "Invalid type specified: '" .. tostring(mode) .. "'"
	end

	local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
	local success, data, keyInfo = pcall(function()
		return dataStore:GetAsync(tostring(key))
	end)

	if not success then
		return nil,
			"Failed to get data from '" .. tostring(storeName) .. "' for key '" .. tostring(key) .. "': " .. tostring(data)
	end

	local metadata = if keyInfo then keyInfo:GetMetadata() else nil
	if mode == "All" then
		return { Value = data, Meta = metadata }
	elseif mode == "Value" then
		return data
	else
		return metadata
	end
end

Store.Add = function(storeName: string, key: string | number, value: any): (boolean, string?)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return false, "DataStore configuration not found for '" .. tostring(storeName) .. "'"
	end
	if key == nil then
		return false, "Key cannot be nil"
	end

	local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
	local success, err = pcall(function()
		dataStore:SetAsync(tostring(key), value)
	end)

	if success then
		return true
	else
		return false,
			"Failed to add data to '" .. tostring(storeName) .. "' for key '" .. tostring(key) .. "': " .. tostring(err)
	end
end

-- this transformation may not actually work but I believe the idea is what is needed for this to be correct
Store.Update = function(
	storeName: string,
	key: string | number,
	transformation: (...any) -> ...any,
	returnUpdate: boolean?
): (any, string?, DataStoreKeyInfo?)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return false, "DataStore configuration not found for '" .. tostring(storeName) .. "'", nil
	end
	if key == nil then
		return false, "Key cannot be nil", nil
	end

	local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
	local success, data, keyInfo = pcall(function()
		return dataStore:UpdateAsync(tostring(key), transformation)
	end)

	if success then
		return (if returnUpdate then data else true), nil, keyInfo
	else
		return false,
			"Failed to update data in '"
				.. tostring(storeName)
				.. "' for key '"
				.. tostring(key)
				.. "': "
				.. tostring(data),
			nil
	end
end

Store.Remove = function(storeName: string, key: string | number, returnUpdate: boolean?): (any, string?)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return false, "DataStore configuration not found for '" .. tostring(storeName) .. "'"
	end
	if key == nil then
		return false, "Key cannot be nil"
	end

	local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
	local success, removedValue = pcall(function()
		return dataStore:RemoveAsync(tostring(key))
	end)

	if success then
		return if returnUpdate then removedValue else true
	else
		return false,
			"Failed to remove data from '"
				.. tostring(storeName)
				.. "' for key '"
				.. tostring(key)
				.. "': "
				.. tostring(removedValue)
	end
end

Store.Increment = function(
	storeName: string,
	key: string | number,
	amount: number,
	returnUpdate: boolean?
): (any, string?)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return false, "DataStore configuration not found for '" .. tostring(storeName) .. "'"
	end
	if key == nil then
		return false, "Key cannot be nil"
	end

	local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
	local success, newValue = pcall(function()
		return dataStore:IncrementAsync(tostring(key), amount)
	end)

	if success then
		return if returnUpdate then newValue else true
	else
		return false,
			"Failed to increment data in '"
				.. tostring(storeName)
				.. "' for key '"
				.. tostring(key)
				.. "' by "
				.. tostring(amount)
				.. ": "
				.. tostring(newValue)
	end
end

Store.GetManyKeyData = function(
	storeName: string,
	keys: { string | number },
	dataType: ("Value" | "Meta" | "All")?
): ({ [string]: any }?, { [string]: string } | string | nil)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return nil, "DataStore configuration not found for '" .. tostring(storeName) .. "'"
	end
	if typeof(keys) ~= "table" then
		return nil, "Keys must be a table"
	end

	local mode = dataType or "All"
	if mode ~= "All" and mode ~= "Value" and mode ~= "Meta" then
		return nil, "Invalid type specified: '" .. tostring(mode) .. "'"
	end

	local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
	local results = {}
	local errors = {}

	-- BatchGetAsync only supports OrderedDataStore; fetch standard DataStore keys individually.
	for _, key in ipairs(keys) do
		local keyStr = tostring(key)
		local success, data, keyInfo = pcall(function()
			return dataStore:GetAsync(keyStr)
		end)

		if not success then
			errors[keyStr] = tostring(data)
		else
			local metadata = if keyInfo then keyInfo:GetMetadata() else nil
			if mode == "All" then
				results[keyStr] = { Value = data, Meta = metadata }
			elseif mode == "Value" then
				results[keyStr] = data
			else
				results[keyStr] = metadata
			end
		end
	end

	if next(errors) ~= nil then
		return results, errors
	end
	return results, nil
end

return Store
