-- Main entry point for LOLY SHOP
-- Screen-based shop application

io.write("1. Загрузка модулей... ")
local Config = require("config")
local App = require("app/App")
io.write("OK\n")

-- Utilities
io.write("2. Загрузка утилит... ")
local Logger = require("utils/logger")
local FileManager = require("utils/file_manager")
local Utils = require("utils/utils")
io.write("OK\n")

io.write("3. Загрузка моделей и экранов... ")
local ShopModel = require("models/ShopModel")
local Inventory = require("models/Inventory")
local UserBalance = require("models/UserBalance")
local SetupScreen = require("screens/setup/SetupScreen")
local ShopScreen = require("screens/shop/ShopScreen")
local AdminScreen = require("screens/admin/AdminScreen")
local LogsScreen = require("screens/logs/LogsScreen")
io.write("OK\n")

-- Initialize utilities
io.write("4. Инициализация файлового менеджера... ")
local fileManager = FileManager.new(Config)
local savedCurrencies = fileManager:readFile(Config.currenciesPath)
if savedCurrencies and type(savedCurrencies) == "table" then
    Config.currencies = savedCurrencies
end
io.write("OK\n")

io.write("5. Инициализация баланса пользователей... ")
local userBalance = UserBalance.new(fileManager)
io.write("OK\n")

io.write("6. Инициализация логгера... ")
local logger = Logger.new(Config.logFilePath, Config.modemPort, userBalance, Config, fileManager)
io.write("OK\n")

-- Initialize app
io.write("7. Создание экземпляра приложения... ")
local app = App.new(Config)
app.logger = logger
app.fileManager = fileManager
app.utils = Utils
app.userBalance = userBalance
io.write("OK\n")

-- Create shared models
io.write("8. Инициализация моделей... ")
local model = ShopModel.new()
model.app = app -- Связываем модель с приложением

-- Загружаем данные из файлов
local shopItems = fileManager:readFile(Config.shopItemsPath)
if shopItems then
    for _, item in ipairs(shopItems) do
        model:addItem(item)
    end
    io.write("Загружено товаров: " .. #shopItems .. "... ")
end

local categories = fileManager:readFile(Config.categoriesPath)
if categories then
    model:loadCategories(categories)
    io.write("Загружено категорий: " .. #categories .. "... ")
end
local inventory = Inventory.new({ config = Config })
inventory:setup(model)
io.write("OK\n")

-- Create screens
io.write("9. Создание экранов... ")
local setupScreen = SetupScreen.new(model)
local shopScreen = ShopScreen.new(model, inventory, userBalance)
local adminScreen = AdminScreen.new(model)
local logsScreen = LogsScreen.new(model, logger, Config)
io.write("OK\n")

-- Register screens with the app
io.write("10. Регистрация экранов... ")
app:registerScreen("setup", setupScreen)
app:registerScreen("shop", shopScreen)
app:registerScreen("admin", adminScreen)
app:registerScreen("logs", logsScreen)
io.write("OK\n")

-- Start application
io.write("11. Запуск приложения...\n")

-- Запускаем приложение с начальным экраном setup
app:start("setup")
