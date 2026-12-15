local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")

local DashboardWidget = require("dashboard")
local Sync = require("sync")

local ok_local, local_cfg = pcall(require, "local_config")
if not ok_local or type(local_cfg) ~= "table" then
    local_cfg = {}
end

local AUTOLAUNCH_FLAG = DataStorage:getSettingsDir() .. "/kindledesk_autolaunch"
local STANDALONE_FLAG = DataStorage:getSettingsDir() .. "/kindledesk_standalone"

local KindleDesk = WidgetContainer:extend{
    name = "kindledesk",
    is_doc_only = false,
}

local function consumeFlag(path)
    local f = io.open(path, "r")
    if f then
        local content = f:read("*a") or ""
        f:close()
        os.remove(path)
        return true, content
    end
    return false, ""
end

function KindleDesk:init()
    self.settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/kindledesk.lua")

    if (self.settings:readSetting("worker_url") or "") == "" and (local_cfg.worker_url or "") ~= "" then
        self.settings:saveSetting("worker_url", local_cfg.worker_url)
    end
    if (self.settings:readSetting("api_token") or "") == "" and (local_cfg.api_token or "") ~= "" then
        self.settings:saveSetting("api_token", local_cfg.api_token)
    end
    if not self.settings:has("sync_times") then
        self.settings:saveSetting("sync_times", local_cfg.sync_times or { "05:00", "12:30" })
    end
    if not self.settings:has("auto_manage_wifi") then
        self.settings:saveSetting("auto_manage_wifi", local_cfg.auto_manage_wifi ~= false)
    end
    if not self.settings:has("default_landscape") then
        self.settings:saveSetting("default_landscape", local_cfg.default_landscape ~= false)
    end
    self.settings:flush()

    self.ui.menu:registerToMainMenu(self)
    self:scheduleNextAutoSync()

    -- Support instant 1-tap launch directly from Kindle Homescreen shortcut (skip FileManager flash)
    local should_launch = consumeFlag(AUTOLAUNCH_FLAG)
    local standalone = consumeFlag(STANDALONE_FLAG)
    if should_launch then
        local Screen = require("device").screen
        local orig_rot = Screen:getRotationMode()
        if self.settings:readSetting("default_landscape") ~= false then
            local landscape = Screen.DEVICE_ROTATED_CLOCKWISE or 1
            if orig_rot ~= landscape then
                pcall(function()
                    Screen:setRotationMode(landscape)
                end)
            end
        end
        UIManager:nextTick(function()
            if self.active_dashboard and UIManager:isWidgetShown(self.active_dashboard) then
                return
            end
            self:openDashboard(standalone, "today", orig_rot)
        end)
    end
end

function KindleDesk:secondsUntilNextSync()
    local sync_times = self.settings:readSetting("sync_times") or { "05:00", "12:30" }
    local now = os.time()
    local t = os.date("*t", now)
    local best = nil

    for _, hhmm in ipairs(sync_times) do
        local hh, mm = hhmm:match("^(%d%d?):(%d%d)$")
        if hh and mm then
            local target = os.time({
                year = t.year,
                month = t.month,
                day = t.day,
                hour = tonumber(hh),
                min = tonumber(mm),
                sec = 0,
            })
            if target <= now + 5 then
                target = target + 86400
            end
            local diff = target - now
            if not best or diff < best then
                best = diff
            end
        end
    end

    return best or 43200
end

function KindleDesk:scheduleNextAutoSync()
    if self._sync_cb then
        UIManager:unschedule(self._sync_cb)
    end
    local delay = self:secondsUntilNextSync()
    logger.info("KindleDesk: next scheduled sync in", delay, "seconds")
    self._sync_cb = function()
        self:runScheduledSync()
    end
    UIManager:scheduleIn(delay, self._sync_cb)
end

function KindleDesk:runScheduledSync()
    Sync.fetchNow(self.settings, false, function(data, err)
        if self.active_dashboard and UIManager:isWidgetShown(self.active_dashboard) then
            self.active_dashboard:updateData(data, err)
        end
        self:scheduleNextAutoSync()
    end)
end

function KindleDesk:openDashboard(exit_on_close, initial_tab, orig_rotation)
    local cached = Sync.loadCache()
    self.active_dashboard = DashboardWidget:new{
        settings = self.settings,
        data = cached,
        initial_tab = initial_tab or "today",
        exit_on_close = (exit_on_close ~= false),
        orig_rotation = orig_rotation,
        onRefresh = function(done, task_scope)
            Sync.fetchNow(self.settings, true, done, task_scope)
        end,
        onFetchAllTasks = function(done)
            Sync.fetchAllTasks(self.settings, done)
        end,
        onCompleteTask = function(project_id, task_id, done)
            Sync.completeTask(self.settings, project_id, task_id, done)
        end,
        onCheckinHabit = function(habit_id, opts, done)
            Sync.checkinHabit(self.settings, habit_id, opts, done)
        end,
        onSaveCache = function(d)
            Sync.saveCache(d)
        end,
        onExitApp = function()
            UIManager:quit()
        end,
    }
    UIManager:show(self.active_dashboard)
end

function KindleDesk:promptInput(title, key, default_val)
    local dlg
    dlg = InputDialog:new{
        title = title,
        input = tostring(self.settings:readSetting(key) or default_val or ""),
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function() UIManager:close(dlg) end,
                },
                {
                    text = _("Save"),
                    is_enter_default = true,
                    callback = function()
                        self.settings:saveSetting(key, dlg:getInputText())
                        self.settings:flush()
                        UIManager:close(dlg)
                        UIManager:show(InfoMessage:new{ text = _("Saved."), timeout = 2 })
                    end,
                },
            },
        },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function KindleDesk:addToMainMenu(menu_items)
    menu_items.kindledesk = {
        text = _("Kindle Desk"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Open Kindle Desk"),
                callback = function() self:openDashboard(false, "day") end,
            },
            {
                text = _("Sync Calendar Now"),
                callback = function()
                    Sync.fetchNow(self.settings, true, function(data, err)
                        if data then
                            UIManager:show(InfoMessage:new{
                                text = string.format(_("Synced %d events."), #(data.events or {})),
                                timeout = 3,
                            })
                        else
                            UIManager:show(InfoMessage:new{
                                text = _("Sync error: ") .. tostring(err),
                                timeout = 4,
                            })
                        end
                    end)
                end,
            },
            {
                text = _("Set Cloudflare Worker URL"),
                callback = function()
                    self:promptInput(_("Cloudflare Worker URL"), "worker_url", "")
                end,
            },
            {
                text = _("Set API Token"),
                callback = function()
                    self:promptInput(_("API Token (optional)"), "api_token", "")
                end,
            },
            {
                text = _("Open in Landscape Mode"),
                checked_func = function()
                    return self.settings:readSetting("default_landscape") ~= false
                end,
                callback = function()
                    local cur = self.settings:readSetting("default_landscape") ~= false
                    self.settings:saveSetting("default_landscape", not cur)
                    self.settings:flush()
                end,
            },
            {
                text = _("Auto-Manage Wi-Fi on Sync"),
                checked_func = function()
                    return self.settings:readSetting("auto_manage_wifi") ~= false
                end,
                callback = function()
                    local cur = self.settings:readSetting("auto_manage_wifi") ~= false
                    self.settings:saveSetting("auto_manage_wifi", not cur)
                    self.settings:flush()
                end,
            },
        },
    }
end

return KindleDesk
