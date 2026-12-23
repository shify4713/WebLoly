-- Фоновое автообновление товаров, категорий и курса приёма с GitHub (без перезагрузки)
local component = require("component")
local event = require("event")
local serialization = require("serialization")

local AutoSync = {}
AutoSync.__index = AutoSync

function AutoSync.new(app)
    local self = setmetatable({}, AutoSync)
    self.app = app
    self.timerId = nil
    self.isSyncing = false
    self.lastRaw = {
        items = nil,
        categories = nil,
        currencies = nil
    }
    return self
end

function AutoSync:fetch(relPath)
    local cfg = self.app and self.app.config and self.app.config.autoSync
    if not cfg or not cfg.repoBase or cfg.repoBase == "" then
        return nil
    end
    if not component.isAvailable("internet") then
        return nil
    end

    local internet = require("internet")
    local base = cfg.repoBase:gsub("/+$", "")
    local url = base .. "/" .. relPath
    local headers = nil
    if cfg.githubToken and cfg.githubToken ~= "" then
        headers = {
            ["Authorization"] = "Bearer " .. cfg.githubToken,
            ["User-Agent"] = "LOLY-SHOP-OpenComputers"
        }
    end

    local ok, handle = pcall(internet.request, url, nil, headers)
    if not ok or not handle then
        return nil
    end

    local chunks = {}
    local readOk = pcall(function()
        for chunk in handle do
            table.insert(chunks, chunk)
        end
    end)
    if not readOk or #chunks == 0 then
        return nil
    end

    local content = table.concat(chunks)
    -- Снимаем UTF-8 BOM, если есть
    content = content:gsub("^\239\187\191", "")
    return content
end

function AutoSync:syncOnce(force)
    if self.isSyncing then return false, "Синхронизация уже идёт" end
    local app = self.app
    local config = app and app.config
    local cfg = config and config.autoSync
    if not cfg or not cfg.repoBase or cfg.repoBase == "" then
        return false, "Не указан autoSync.repoBase в config.lua"
    end
    if not force and not cfg.enabled then
        return false, "Автообновление выключено"
    end

    -- Не мешаем, пока админ сидит в админке/логах или открыт диалог покупки
    if not force then
        if app.isProtectedScreen and app:isProtectedScreen() then
            return false
        end
        local shopScreen = app.screens and app.screens["shop"]
        if shopScreen and shopScreen.ui and shopScreen.ui.currentItemDialog then
            return false
        end
    end

    self.isSyncing = true
    local changed = false
    local model = app:getModel()
    local fileManager = app.fileManager

    pcall(function()
        local function checkFile(key, relPath, applyFn)
            local raw = self:fetch(relPath)
            if not raw or raw == "" then return end
            if self.lastRaw[key] == raw then return end

            local ok, parsed = pcall(serialization.unserialize, raw)
            if not ok or type(parsed) ~= "table" then
                return
            end

            self.lastRaw[key] = raw
            if applyFn(parsed) then
                changed = true
            end
        end

        checkFile("categories", "home/categories.txt", function(data)
            if model then
                model.categories = data
                if fileManager and config.categoriesPath then
                    fileManager:writeFile(config.categoriesPath, data)
                end
                return true
            end
            return false
        end)

        checkFile("items", "home/shopItems.txt", function(data)
            if model then
                model.allItems = data
                model:clearItemStockCache()
                if fileManager and config.shopItemsPath then
                    fileManager:writeFile(config.shopItemsPath, data)
                end
                return true
            end
            return false
        end)

        checkFile("currencies", "home/currencies.txt", function(data)
            config.currencies = data
            if fileManager and config.currenciesPath then
                fileManager:writeFile(config.currenciesPath, data)
            end
            return true
        end)
    end)

    self.isSyncing = false

    if changed and app.currentScreen == shopScreen and shopScreen.ui then
        pcall(function()
            if shopScreen.ui.drawInterface then
                shopScreen.ui:drawInterface()
            elseif shopScreen.ui.refreshItems then
                shopScreen.ui:refreshItems()
            end
            app:draw()
        end)
    end

    return changed
end

function AutoSync:start()
    self:stop()
    local cfg = self.app and self.app.config and self.app.config.autoSync
    if not cfg or not cfg.enabled or not cfg.repoBase or cfg.repoBase == "" then
        return
    end

    local interval = math.max(15, tonumber(cfg.interval) or 60)
    self.timerId = event.timer(interval, function()
        self:syncOnce()
        return true
    end, math.huge)
end

function AutoSync:stop()
    if self.timerId then
        event.cancel(self.timerId)
        self.timerId = nil
    end
end

return AutoSync
