-- Ultra-fast standalone launcher for Kindle Desk (bypasses FileManager & unrelated plugins)
local DataStorage = require("datastorage")
local Device = require("device")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Screen = Device.screen
local PLUGIN_DIR = (debug.getinfo(1, "S").source:match("@?(.*[/\\])") or "./"):gsub("[/\\]$", "")
package.path = PLUGIN_DIR .. "/?.lua;" .. package.path

local DashboardWidget = require("dashboard")
local Sync = require("sync")

local ok_local, local_cfg = pcall(require, "local_config")
if not ok_local or type(local_cfg) ~= "table" then
    local_cfg = {}
end

local SETTINGS_DIR = DataStorage:getSettingsDir()
local AUTOLAUNCH_FLAG = SETTINGS_DIR .. "/kindledesk_autolaunch"
local STANDALONE_FLAG = SETTINGS_DIR .. "/kindledesk_standalone"

local function removeFlag(path)
    local f = io.open(path, "r")
    if f then
        f:close()
        os.remove(path)
        return true
    end
    return false
end

local Standalone = {}

function Standalone.run()
    removeFlag(AUTOLAUNCH_FLAG)
    local standalone = removeFlag(STANDALONE_FLAG)

    local settings = LuaSettings:open(SETTINGS_DIR .. "/kindledesk.lua")
    if (settings:readSetting("worker_url") or "") == "" and (local_cfg.worker_url or "") ~= "" then
        settings:saveSetting("worker_url", local_cfg.worker_url)
    end
    if (settings:readSetting("api_token") or "") == "" and (local_cfg.api_token or "") ~= "" then
        settings:saveSetting("api_token", local_cfg.api_token)
    end
    if not settings:has("sync_times") then
        settings:saveSetting("sync_times", local_cfg.sync_times or { "05:00", "12:30" })
    end
    if not settings:has("auto_manage_wifi") then
        settings:saveSetting("auto_manage_wifi", local_cfg.auto_manage_wifi ~= false)
    end
    if not settings:has("default_landscape") then
        settings:saveSetting("default_landscape", local_cfg.default_landscape ~= false)
    end
    settings:flush()

    local orig_rot = Screen:getRotationMode()
    if settings:readSetting("default_landscape") ~= false then
        local landscape = Screen.DEVICE_ROTATED_CLOCKWISE or 1
        if orig_rot ~= landscape then
            pcall(function()
                Screen:setRotationMode(landscape)
            end)
        end
    end

    local cached = Sync.loadCache()
    local dash
    dash = DashboardWidget:new{
        settings = settings,
        data = cached,
        initial_tab = "today",
        exit_on_close = (standalone ~= false),
        orig_rotation = orig_rot,
        onRefresh = function(done, task_scope)
            Sync.fetchNow(settings, true, done, task_scope)
        end,
        onFetchAllTasks = function(done)
            Sync.fetchAllTasks(settings, done)
        end,
        onCompleteTask = function(project_id, task_id, done)
            Sync.completeTask(settings, project_id, task_id, done)
        end,
        onCheckinHabit = function(habit_id, opts, done)
            Sync.checkinHabit(settings, habit_id, opts, done)
        end,
        onSaveCache = function(d)
            Sync.saveCache(d)
        end,
        onExitApp = function()
            UIManager:quit()
        end,
    }

    local function secondsUntilNextSync()
        local sync_times = settings:readSetting("sync_times") or { "05:00", "12:30" }
        local now = os.time()
        local t = os.date("*t", now)
        local best = nil
        for _, hhmm in ipairs(sync_times) do
            local hh, mm = hhmm:match("^(%d%d?):(%d%d)$")
            if hh and mm then
                local target = os.time({
                    year = t.year, month = t.month, day = t.day,
                    hour = tonumber(hh), min = tonumber(mm), sec = 0,
                })
                if target <= now + 5 then target = target + 86400 end
                local diff = target - now
                if not best or diff < best then best = diff end
            end
        end
        return best or 43200
    end

    local function scheduleSync()
        local delay = secondsUntilNextSync()
        logger.info("KindleDesk standalone: next scheduled sync in", delay, "seconds")
        UIManager:scheduleIn(delay, function()
            Sync.fetchNow(settings, false, function(data, err)
                if dash and UIManager:isWidgetShown(dash) then
                    dash:updateData(data, err)
                end
                scheduleSync()
            end)
        end)
    end

    scheduleSync()
    UIManager:show(dash)
    return UIManager:run()
end

return Standalone
