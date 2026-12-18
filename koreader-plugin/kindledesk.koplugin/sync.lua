local DataStorage = require("datastorage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local json = require("json")
local logger = require("logger")
local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")
local http = require("socket.http")
local https = require("ssl.https")

local Sync = {}

local CACHE_PATH = DataStorage:getSettingsDir() .. "/kindledesk_cache.json"

local function sanitizeJson(val)
    local t = type(val)
    if t == "table" then
        for k, v in pairs(val) do
            local vt = type(v)
            if vt == "table" then
                sanitizeJson(v)
            elseif vt ~= "string" and vt ~= "number" and vt ~= "boolean" then
                val[k] = nil
            end
        end
        return val
    elseif t == "string" or t == "number" or t == "boolean" then
        return val
    end
    return nil
end

function Sync.loadCache()
    local f = io.open(CACHE_PATH, "r")
    if not f then return nil end
    local raw = f:read("*a")
    f:close()
    if not raw or raw == "" then return nil end
    local ok, parsed = pcall(json.decode, raw)
    if ok and type(parsed) == "table" then
        return sanitizeJson(parsed)
    end
    return nil
end

function Sync.saveCache(data)
    local ok, encoded = pcall(json.encode, data)
    if not ok then return false end
    local f = io.open(CACHE_PATH, "w")
    if not f then return false end
    f:write(encoded)
    f:close()
    return true
end

local function buildPathUrl(worker_url, api_token, path)
    local base = worker_url:gsub("/+$", "")
    if api_token and api_token ~= "" then
        return base .. path .. "?token=" .. api_token
    end
    return base .. path
end

local function httpRequestJson(url, method, payload_table)
    local body = {}
    local req_fn = url:match("^https://") and https.request or http.request
    local headers = {
        ["User-Agent"] = "KindleDesk-KOReader/1.0",
        ["Accept"] = "application/json",
    }
    local source = nil
    if payload_table ~= nil then
        local enc = json.encode(payload_table)
        headers["Content-Type"] = "application/json"
        headers["Content-Length"] = tostring(#enc)
        source = ltn12.source.string(enc)
    end

    socketutil:set_timeout(4, 10)
    local ok, code = req_fn({
        url = url,
        method = method or "GET",
        headers = headers,
        source = source,
        sink = ltn12.sink.table(body),
    })
    socketutil:reset_timeout()
    if not ok then
        return nil, tostring(code or "network error")
    end
    local status = tonumber(code) or 0
    local text = table.concat(body)
    if status < 200 or status >= 300 then
        return nil, "HTTP " .. tostring(status)
    end
    local dec_ok, parsed = pcall(json.decode, text)
    if not dec_ok or type(parsed) ~= "table" then
        return nil, "Invalid JSON response"
    end
    return sanitizeJson(parsed), nil
end

local function runWithWifi(settings, worker_fn, callback)
    local worker_url = settings:readSetting("worker_url") or ""
    if worker_url == "" then
        callback(nil, "Worker URL not configured")
        return
    end
    local api_token = settings:readSetting("api_token") or ""
    local was_online = NetworkMgr:isOnline()
    local finished = false

    local function finish(data, err)
        if finished then return end
        finished = true
        callback(data, err)
    end

    local function exec()
        if finished then return end
        local data, err = worker_fn(worker_url, api_token)
        finish(data, err)
    end

    if was_online then
        UIManager:nextTick(exec)
        return
    end

    -- Never toggle Flight Mode (turnOffWifi) off after syncing; only try waking Wi-Fi if offline
    if NetworkMgr.turnOnWifiAndWaitForConnection then
        logger.info("KindleDesk: waking Wi-Fi for sync")
        local timeout_cb
        timeout_cb = function()
            if not finished then
                logger.warn("KindleDesk: Wi-Fi connect timed out")
                finish(nil, "Wi-Fi offline (tap Panel)")
            end
        end
        UIManager:scheduleIn(12, timeout_cb)
        local ok_call = pcall(function()
            NetworkMgr:turnOnWifiAndWaitForConnection(function()
                UIManager:unschedule(timeout_cb)
                UIManager:nextTick(exec)
            end)
        end)
        if not ok_call then
            UIManager:unschedule(timeout_cb)
            finish(nil, "Wi-Fi offline (tap Panel)")
        end
    elseif NetworkMgr.turnOnWifi then
        logger.info("KindleDesk: turning Wi-Fi on for sync")
        local ok_call = pcall(function()
            NetworkMgr:turnOnWifi(function()
                UIManager:scheduleIn(2, exec)
            end)
        end)
        if not ok_call then
            finish(nil, "Wi-Fi offline (tap Panel)")
        end
    else
        finish(nil, "Wi-Fi offline (tap Panel)")
    end
end

local function appendQuery(url, kv)
    return url .. (url:find("?", 1, true) and "&" or "?") .. kv
end

function Sync.fetchNow(settings, force_refresh, callback, task_scope)
    runWithWifi(settings, function(worker_url, api_token)
        local url = buildPathUrl(worker_url, api_token, force_refresh and "/refresh" or "/dashboard.json")
        if task_scope == "all" then
            url = appendQuery(url, "taskScope=all")
        end
        local data, err = httpRequestJson(url, "GET", nil)
        if data then
            Sync.saveCache(data)
        end
        return data, err
    end, callback)
end

function Sync.fetchAllTasks(settings, callback)
    runWithWifi(settings, function(worker_url, api_token)
        local url = appendQuery(buildPathUrl(worker_url, api_token, "/ticktick/tasks"), "scope=all")
        return httpRequestJson(url, "GET", nil)
    end, callback)
end

function Sync.completeTask(settings, project_id, task_id, callback)
    runWithWifi(settings, function(worker_url, api_token)
        local url = buildPathUrl(worker_url, api_token, "/ticktick/complete")
        return httpRequestJson(url, "POST", { projectId = project_id, taskId = task_id })
    end, callback)
end

function Sync.checkinHabit(settings, habit_id, opts, callback)
    opts = opts or {}
    runWithWifi(settings, function(worker_url, api_token)
        local url = buildPathUrl(worker_url, api_token, "/ticktick/habit/checkin")
        return httpRequestJson(url, "POST", {
            habitId = habit_id,
            stamp = opts.stamp,
            value = opts.value,
            goal = opts.goal,
            status = opts.status,
            checkinId = opts.checkinId,
        })
    end, callback)
end

return Sync
