local ShopModel = {}

local SORT_ORDER = { "default", "price_asc", "price_desc", "name" }

function ShopModel.new()
    local self = setmetatable({}, { __index = ShopModel })

    -- Internal state
    self.interface = nil
    self.crystal = nil
    self.db = nil
    self.currentUser = "Unknown"
    self.selectedCategory = nil
    self.selectedCategoryForUI = nil
    self.searchText = ""
    self.sortMode = "default"
    self.allItems = {}
    self.itemStockCache = {}
    self.categories = {}
    self.ui = {
        itemListWidget = nil,
        searchInput = nil,
        noItemsText = nil,
        selectedItemIndex = nil
    }

    -- Auth state
    self.isLoggedIn = false
    self.logoutTimer = nil
    self.loginTimestamp = nil
    self.autoLogoutTime = 35 -- синхронизировано с config.lua

    self.app = nil

    return self
end

function ShopModel:setInterface(interface)
    self.interface = interface
end

function ShopModel:setCrystal(crystal)
    self.crystal = crystal
end

function ShopModel:setDatabase(db)
    self.db = db
end

function ShopModel:setCurrentUser(user)
    local previousUser = self.currentUser
    self.currentUser = user
    if previousUser ~= user then
        self.isLoggedIn = false
        self.loginTimestamp = nil
        if self.logoutTimer then
            self.logoutTimer = nil
        end
    end
end

function ShopModel:selectCategory(category)
    local allLabel = (self.app and self.app.config and self.app.config.language and self.app.config.language.all_categories) or "Все"
    if category == nil or category == "Все категории" or category == allLabel then
        self.selectedCategory = nil
        self.selectedCategoryForUI = nil
    else
        self.selectedCategory = category
        self.selectedCategoryForUI = category
    end

    self.itemStockCache = {}
    return self.selectedCategory
end

function ShopModel:setSearchText(text)
    self.searchText = text or ""
    return self.searchText
end

function ShopModel:getSelectedCategory()
    return self.selectedCategory
end

function ShopModel:getSelectedCategoryForUI()
    return self.selectedCategoryForUI
end

function ShopModel:getSearchText()
    return self.searchText
end

function ShopModel:setSortMode(mode)
    self.sortMode = mode or "default"
    return self.sortMode
end

function ShopModel:getSortMode()
    return self.sortMode or "default"
end

function ShopModel:cycleSortMode()
    local idx = 1
    for i, m in ipairs(SORT_ORDER) do
        if m == self.sortMode then
            idx = i
            break
        end
    end
    idx = (idx % #SORT_ORDER) + 1
    self.sortMode = SORT_ORDER[idx]
    return self.sortMode
end

function ShopModel:clearAllItems()
    self.allItems = {}
    return self.allItems
end

function ShopModel:addItem(item)
    table.insert(self.allItems, item)
end

function ShopModel:getAllItems()
    return self.allItems
end

function ShopModel:getFilteredItems()
    local result = {}
    local trimmedSearch = string.lower(self.searchText or "")

    for _, item in ipairs(self.allItems) do
        if not item or not item.id or not item.displayName or item.displayName == "" then
            goto continue
        end

        local displayName = item.displayName or ""
        local categoryMatch = self.selectedCategory == nil or item.category == self.selectedCategory
        local searchMatch = trimmedSearch == "" or string.find(string.lower(displayName), trimmedSearch, 1, true) ~= nil

        if categoryMatch and searchMatch then
            local displayItem = {}
            for k, v in pairs(item) do
                displayItem[k] = v
            end
            displayItem.displayCategory = self:getCategoryNameById(item.category)
            table.insert(result, displayItem)
        end

        ::continue::
    end

    if self.sortMode == "price_asc" then
        table.sort(result, function(a, b)
            return (tonumber(a.price) or 0) < (tonumber(b.price) or 0)
        end)
    elseif self.sortMode == "price_desc" then
        table.sort(result, function(a, b)
            return (tonumber(a.price) or 0) > (tonumber(b.price) or 0)
        end)
    elseif self.sortMode == "name" then
        table.sort(result, function(a, b)
            return string.lower(a.displayName or "") < string.lower(b.displayName or "")
        end)
    end

    return result
end

function ShopModel:loadCategories(categoriesFile)
    self.categories = categoriesFile or {}
    return self.categories
end

function ShopModel:ensureDefaultCategories()
    if not self.categories or #self.categories == 0 then
        self:addCategory({ id = "general", name = "Основные" })
        self:addCategory({ id = "blocks", name = "Блоки" })
        self:addCategory({ id = "items", name = "Предметы" })
    end
end

function ShopModel:getCategoryById(categoryId)
    for _, category in ipairs(self.categories) do
        if category.id == categoryId then
            return category
        end
    end
    return nil
end

function ShopModel:getCategoryNameById(categoryId)
    local category = self:getCategoryById(categoryId)
    return category and category.name or categoryId
end

function ShopModel:getAllCategories()
    local allLabel = (self.app and self.app.config and self.app.config.language and self.app.config.language.all_categories) or "Все"
    local categories = { allLabel }
    for _, category in ipairs(self.categories) do
        table.insert(categories, category.name)
    end
    return categories
end

function ShopModel:getAllCategoriesWithId()
    return self.categories
end

function ShopModel:getCategories()
    local categories = {}
    for _, category in ipairs(self.categories) do
        table.insert(categories, category.name)
    end
    return categories
end

function ShopModel:getCategoryIdByName(name)
    for _, category in ipairs(self.categories) do
        if category.name == name then
            return category.id
        end
    end
    return nil
end

function ShopModel:getCachedItemStock(item)
    if not item or not item.id then
        return 0
    end
    local cacheKey = item.id
    if item.dmg then
        cacheKey = cacheKey .. ":" .. item.dmg
    end
    return self.itemStockCache[cacheKey]
end

function ShopModel:setCachedItemStock(item, qty)
    if not item or not item.id then
        return
    end
    local cacheKey = item.id
    if item.dmg then
        cacheKey = cacheKey .. ":" .. item.dmg
    end
    self.itemStockCache[cacheKey] = qty
end

function ShopModel:clearItemStockCache()
    self.itemStockCache = {}
end

-- Login functions
function ShopModel:login(username)
    local computer = require("computer")
    if not username or username == "" or username == "Unknown" then
        return false
    end

    self.currentUser = username
    self.isLoggedIn = true
    self.loginTimestamp = computer.uptime()

    if self.app and self.app.config and self.app.config.autoLogoutTime then
        self.autoLogoutTime = self.app.config.autoLogoutTime
    end

    return true
end

function ShopModel:logout()
    self.isLoggedIn = false
    self.loginTimestamp = nil
    self.currentUser = "Unknown"
    if self.logoutTimer then
        self.logoutTimer = nil
    end
    return true
end

function ShopModel:isUserLoggedIn()
    return self.isLoggedIn
end

function ShopModel:updateLoginTimer()
    if self.isLoggedIn and self.loginTimestamp then
        local computer = require("computer")
        self.loginTimestamp = computer.uptime()
        return true
    end
    return false
end

function ShopModel:getRemainingTime()
    if not self.isLoggedIn or not self.loginTimestamp then
        return 0
    end

    local computer = require("computer")
    local elapsed = computer.uptime() - self.loginTimestamp
    local remaining = self.autoLogoutTime - elapsed

    if remaining <= 0 then
        self:logout()
        return 0
    end

    return math.floor(remaining)
end

-- Admin methods
function ShopModel:addOrUpdateItem(item)
    if not item or not item.id or not item.displayName then
        return false
    end

    for i, existingItem in ipairs(self.allItems) do
        if existingItem.id == item.id and existingItem.dmg == item.dmg then
            self.allItems[i] = item
            self:saveItemsToFile()
            return true
        end
    end

    table.insert(self.allItems, item)
    self:saveItemsToFile()
    return true
end

function ShopModel:removeItem(item)
    if not item or not item.id then
        return false
    end

    for i, existingItem in ipairs(self.allItems) do
        if existingItem.id == item.id and existingItem.dmg == item.dmg then
            table.remove(self.allItems, i)
            self:saveItemsToFile()
            return true
        end
    end

    return false
end

function ShopModel:addCategory(category)
    if not category or not category.id or not category.name then
        return false
    end

    for _, existingCategory in ipairs(self.categories) do
        if existingCategory.id == category.id then
            return false
        end
    end

    table.insert(self.categories, category)
    self:saveCategoryToFile()
    return true
end

function ShopModel:saveItemsToFile()
    local serialization = require("serialization")
    if self.app and self.app.fileManager and self.app.config and self.app.config.shopItemsPath then
        if self.app.fileManager:writeFile(self.app.config.shopItemsPath, self.allItems) then
            return true
        end
    end

    local file = io.open("/home/shopItems.txt", "w")
    if file then
        file:write(serialization.serialize(self.allItems))
        file:close()
        return true
    end
    return false
end

function ShopModel:saveCategoryToFile()
    local serialization = require("serialization")
    if self.app and self.app.fileManager and self.app.config and self.app.config.categoriesPath then
        if self.app.fileManager:writeFile(self.app.config.categoriesPath, self.categories) then
            return true
        end
    end

    local file = io.open("/home/categories.txt", "w")
    if file then
        file:write(serialization.serialize(self.categories))
        file:close()
        return true
    end
    return false
end

return ShopModel
