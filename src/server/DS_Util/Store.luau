local DataStoreService = game:GetService("DataStoreService")
local Config = require(script.Parent.Config)
local Store = {}

-- while the code above the below note was written to me this is the most
-- likely place for the entire thing to just be wrong | < oh yea it is, this is probably hella wrong but it should be aight apart from the urinary operators now?
-- also pretty sure some of the calls are just wrong | < may have fixed this
-- also metadata specific stuff just isnt implemented, its all or nothing | < may have fixed this
-- also this should ideally be able to have datastore options passed in but like for later idk?

if not Config then 
	local ConfigService = game:GetService("ConfigService")
	Config = ConfigService:GetConfig("DS_Utils")
	type Datastore = {
		name: string,
		retryOnFailure: boolean?,
		cacheResults: boolean?,
		cacheTime: number?,
	}
	local DataStores:DataStore = Config:GetValue("DataStores")
	local GeneralCon = Config:GetValue("General").Retry

	Config = {
		DataStores = DataStores,
		General = GeneralCon,
	}
end

Store.Get = function(storeName: string, key: string | number, type: "Value"|"Meta"|"All")
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return nil, "DataStore configuration not found for '" .. storeName .. "'"
	else 
		local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
		local success, data = pcall(function()
			return dataStore:GetAsync(tostring(key))
		end)

		if success then
			if type == "All" then
				return data
			else if type == "Value" then
				return data.Value -- these may not be accurate idr
			else if type == "Meta" then
				return data.Meta -- ^^^^^^^^
			else
				return nil, "Invalid type specified: '" .. type .. "'"
			end
		else
			return nil, "Failed to get data from '" .. storeName .. "' for key '" .. key .. "': " .. data
		end
	end
end

Store.Add = function(storeName: string, key: string | number, value: any):(string | boolean)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return "DataStore configuration not found for '", storeName, "'"
	else 
		local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
		local sucess, err = pcall(function() 
			dataStore:SetAsync(tostring(key), value)
		end)

		if sucess then
			return true
		else
			return false, "Failed to add data to '" .. storeName .. "' for key '" .. key .. "': " .. err
		end
	end
end

-- this transformation may not actually work but I believe the idea is what is needed for this to be correct
Store.Update = function(storeName: string, key: string, transformation: (..any)->...any, returnUpdate: boolean?):(string | boolean)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return "DataStore configuration not found for '", storeName, "'"
	else 
		local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
		local sucess, data = pcall(function() 
			dataStore:UpdateAsync(key, transformation)
		end)

		if sucess then
			return returnUpdate ? data : true -- idk if unary if is even allowed in luau but uh ai can fix this easily
		else
			return false, "Failed to update data in '" .. storeName .. "' for key '" .. key
		end
	end
end

Store.Remove = function(storeName: string, key: string, returnUpdate: boolean?): (string | boolean)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return "DataStore configuration not found for '", storeName, "'"
	else 
		local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
		local success, removedValue = pcall(function()
			dataStore:RemoveAsync(key)
		end)

		if success then
			return returnUpdate ? removedValue : true -- idk if unary if is even allowed in luau but uh ai can fix this easily
		else
			return false, "Failed to remove data from '" .. storeName .. "' for key '" .. key
		end
	end
end

Store.Incrememnt = function(storeName: string, key: string, amount: number, returnUpdate: boolean?):(string | boolean)
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return "DataStore configuration not found for '", storeName, "'"
	else 
		local dataStore = DataStoreService:GetDataStore(dataStoreConfig.Name)
		local success, newValue = pcall(function()
			return dataStore:IncrementAsync(key, amount)
		end)

		if success then
			return returnUpdate ? newValue : true -- idk if unary if is even allowed in luau but uh ai can fix this easily
		else 
			return false, "Failed to increment data in '" .. storeName .. "' for key '" .. key .. "' by " .. amount
		end
	end
end

Store.GetManyKeyData = function(storeName: string, keys: { string })
	local dataStoreConfig = Config.DataStores[storeName]
	if not dataStoreConfig then
		return "DataStore configuration not found for '", storeName, "'"
	else 
		local dataStore = Store.Get(storeName)
		local success, results = pcall(function()
			return dataStore:BatchGetAsync(keys)
		end)

		if success then
			return results
		else
			return nil, "Failed to get many key data from '" .. storeName .. "': " .. results
		end
	end
end
