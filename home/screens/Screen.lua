local Screen = {}
Screen.__index = Screen

function Screen.new(name)
    if not name then
        error("Screen must have a name")
    end
    local self = setmetatable({}, Screen)
    self.name = name
    self.app = nil
    self.isVisible = false
    self.isInitialized = false
    return self
end

function Screen:setApp(app)
    if not app then
        error("Attempted to set nil app in Screen")
    end
    self.app = app
    self:initializeUI()
end

function Screen:getApp()
    return self.app
end

function Screen:show(params)
    if not self.app then
        error("Attempted to show screen without app")
        return
    end

    if not self.isInitialized then
        self:initializeUI()
    end

    if self.app.application then
        self.app.application:removeChildren()
        self:onShow(params)
        self.isVisible = true
    else
        error("app.application не доступен в Screen:show")
    end
end

function Screen:hide()
    self:onHide()
    self.isVisible = false
end

function Screen:isShown()
    return self.isVisible
end

function Screen:initializeUI()
    self.isInitialized = true
end

-- Abstract methods that should be overridden by subclasses

function Screen:onShow(params)
    -- Override in subclasses to handle screen initialization
end

function Screen:onHide()
    -- Override in subclasses to handle screen cleanup
end

function Screen:onUserChanged(user)
    -- Override in subclasses to handle user change
end

function Screen:onLogout()
    -- Override in subclasses to handle logout
    -- Default implementation redraws the screen
    if self.ui and self.ui.drawInterface then
        self.ui:drawInterface()
    end
end

return Screen
