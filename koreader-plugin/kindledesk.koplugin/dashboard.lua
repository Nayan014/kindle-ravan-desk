local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local ok_net, NetworkMgr = pcall(require, "ui/network/manager")
if not ok_net then NetworkMgr = nil end
local OverlapGroup = require("ui/widget/overlapgroup")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")

local Screen = Device.screen

-- Note: KOReader's VerticalSpan reserves vertical height via `width = px`
local function vspace(px)
    return VerticalSpan:new{ width = px }
end

local PLUGIN_DIR = (debug.getinfo(1, "S").source:match("@?(.*[/\\])") or "./"):gsub("[/\\]$", "")
local ICON_DIR = PLUGIN_DIR .. "/icons/"

-- Reusable touch wrapper that records its painted geometry for reliable taps inside groups
local TouchBox = InputContainer:extend{}

function TouchBox:init()
    self.dimen = Geom:new{ w = 0, h = 0 }
    self.ges_events = {
        Tap = {
            GestureRange:new{
                ges = "tap",
                range = function() return self.dimen end,
            },
        },
    }
end

function TouchBox:getSize()
    return self[1]:getSize()
end

function TouchBox:onTap()
    if not self.callback then
        return true
    end
    local flashed = false
    local dimen = self.dimen
    if self.tap_flash ~= false and dimen and dimen.w > 0 and dimen.h > 0 then
        UIManager:widgetInvert(self, dimen.x, dimen.y)
        UIManager:setDirty(nil, "fast", dimen)
        UIManager:forceRePaint()
        flashed = true
    end
    self.callback()
    if flashed and self.revert_flash then
        UIManager:widgetInvert(self, dimen.x, dimen.y)
        UIManager:setDirty(nil, "ui", dimen)
    end
    return true
end

function TouchBox:paintTo(bb, x, y)
    local sz = self[1]:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = sz.w, h = sz.h }
    InputContainer.paintTo(self, bb, x, y)
end

local function sourceMeta(src)
    if src == "WORK" then
        return "work.png", "Work Calendar"
    elseif src == "FAM" then
        return "fam.png", "Family Calendar"
    end
    return "pers.png", "Personal Calendar"
end

local function parseYmd(ymd)
    if type(ymd) ~= "string" then return nil end
    local y, m, d = ymd:match("^(%d%d%d%d)-(%d%d)-(%d%d)")
    if not y then return nil end
    return { year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12, min = 0, sec = 0 }
end

local function shiftDate(ymd, delta_days)
    local t = parseYmd(ymd)
    if not t then return os.date("%Y-%m-%d") end
    return os.date("%Y-%m-%d", os.time(t) + delta_days * 86400)
end

local function formatHumanDate(ymd, fmt)
    local t = parseYmd(ymd)
    if not t then return type(ymd) == "string" and ymd or "" end
    return os.date(fmt, os.time(t))
end

local function getMondayOfWeek(ymd)
    local t = parseYmd(ymd)
    if not t then return ymd end
    local ts = os.time(t)
    local wday = tonumber(os.date("%w", ts))
    local offset = (wday == 0) and -6 or (1 - wday)
    return os.date("%Y-%m-%d", ts + offset * 86400)
end

local function shiftMonth(year, month, delta)
    local total = year * 12 + (month - 1) + delta
    local ny = math.floor(total / 12)
    local nm = (total % 12) + 1
    return ny, nm
end

local function daysInMonth(year, month)
    local ny, nm = shiftMonth(year, month, 1)
    local next_first = os.time({ year = ny, month = nm, day = 1, hour = 12 })
    return tonumber(os.date("%d", next_first - 86400))
end

local function hhmmToMinutes(hhmm)
    if not hhmm then return nil end
    local h, m = hhmm:match("^(%d%d?):(%d%d)$")
    if not h then return nil end
    return tonumber(h) * 60 + tonumber(m)
end

local function formatDueBadge(t, today_str, tom_str)
    if type(t) ~= "table" then return nil end
    local d = type(t.dueDate) == "string" and t.dueDate:sub(1, 10) or ""
    if d == "" then return nil end
    if d < today_str then return "Overdue" end
    if d == today_str then return "Today" end
    if d == tom_str then return "Tomorrow" end
    return (type(t.dueLabel) == "string" and t.dueLabel ~= "") and t.dueLabel or d
end

-- Instant tap pill shared across modals and top bar
local function makeChipButton(label, pad_h, pad_v, font_sz, bold, enabled, callback, inverted, icon_file)
    local is_enabled = (enabled ~= false)
    local bg = inverted and Blitbuffer.COLOR_BLACK or (is_enabled and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY_E)
    local fg = inverted and Blitbuffer.COLOR_WHITE or (is_enabled and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_3)
    local text_w = TextWidget:new{
        text = label,
        face = Font:getFace("cfont", font_sz),
        bold = (bold == true),
        fgcolor = fg,
        bgcolor = bg,
    }
    local inner = text_w
    if type(icon_file) == "string" and icon_file ~= "" then
        local ic_sz = math.max(14, font_sz + 1)
        inner = HorizontalGroup:new{
            align = "center",
            ImageWidget:new{
                file = ICON_DIR .. icon_file,
                width = ic_sz,
                height = ic_sz,
                alpha = true,
            },
            HorizontalSpan:new{ width = 6 },
            text_w,
        }
    end
    local chip = FrameContainer:new{
        bordersize = Size.border.thin,
        radius = Size.radius.button,
        background = bg,
        padding_left = pad_h,
        padding_right = pad_h,
        padding_top = pad_v,
        padding_bottom = pad_v,
        inner,
    }
    return TouchBox:new{
        callback = is_enabled and callback or nil,
        chip,
    }
end

local function fmtHabitNum(n)
    local v = tonumber(n) or 0
    if math.abs(v - math.floor(v + 0.5)) < 0.001 then
        return string.format("%d", math.floor(v + 0.5))
    end
    return string.format("%.1f", v)
end

-- Mon-Sun week bar shared by Habit cards and HabitDetailModal (marks Today with thicker border + underline)
local function buildHabitWeekStrip(week_days, today_idx_0, cell_w, cell_h, gap_px, font_sz)
    local labels = { "M", "T", "W", "T", "F", "S", "S" }
    local row = { align = "top" }
    local arr = type(week_days) == "table" and week_days or {}
    local today_1 = (type(today_idx_0) == "number") and (today_idx_0 + 1) or -1
    local fsz = font_sz or 11

    for i = 1, 7 do
        local done = (arr[i] == true)
        local is_today = (i == today_1)
        local bdr = is_today and Size.border.default or Size.border.thin
        local bg = done and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
        local fg = done and Blitbuffer.COLOR_WHITE or (is_today and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_3)

        local box = FrameContainer:new{
            width = cell_w,
            height = cell_h,
            bordersize = bdr,
            color = (is_today or done) and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY,
            radius = 4,
            padding = 0,
            background = bg,
            CenterContainer:new{
                dimen = Geom:new{ w = cell_w - bdr * 2, h = cell_h - bdr * 2 },
                TextWidget:new{
                    text = labels[i],
                    face = Font:getFace("smallinfofont", fsz),
                    bold = (is_today or done),
                    fgcolor = fg,
                    bgcolor = bg,
                },
            },
        }

        local col = VerticalGroup:new{
            align = "center",
            box,
            vspace(2),
            is_today and LineWidget:new{
                dimen = Geom:new{ w = math.max(8, cell_w - 8), h = 3 },
                background = Blitbuffer.COLOR_BLACK,
            } or vspace(3),
        }
        table.insert(row, col)
        if i < 7 then
            table.insert(row, HorizontalSpan:new{ width = gap_px })
        end
    end
    return HorizontalGroup:new(row)
end

-- Centered full-width modal action button with instant tap feedback
local function makeModalButton(label, btn_w, filled, enabled, callback)
    local is_en = (enabled ~= false)
    local bg = filled and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
    local fg = filled and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
    if not is_en then
        bg = Blitbuffer.COLOR_GRAY_E
        fg = Blitbuffer.COLOR_GRAY_3
    end
    return TouchBox:new{
        callback = is_en and callback or nil,
        FrameContainer:new{
            width = btn_w,
            bordersize = Size.border.thick,
            radius = Size.radius.button,
            background = bg,
            padding_top = 8,
            padding_bottom = 8,
            padding_left = 0,
            padding_right = 0,
            CenterContainer:new{
                dimen = Geom:new{ w = btn_w - Size.border.thick * 2, h = 24 },
                TextWidget:new{
                    text = label,
                    face = Font:getFace("cfont", 14),
                    bold = true,
                    fgcolor = fg,
                    bgcolor = bg,
                },
            },
        },
    }
end

-- Word-safe pagination for modal notes using real TextBoxWidget heights
local function paginateModalNotes(text, full_w, box_text_w, face, max_single_h, box_text_h)
    if type(text) ~= "string" or text == "" then
        return {}
    end
    local clean = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    local full_h = TextBoxWidget:new{ text = clean, face = face, width = full_w }:getSize().h
    if full_h <= max_single_h then
        return { clean }
    end

    local page_h = math.max(40, box_text_h)
    local tokens = {}
    local idx = 1
    local len = #clean
    while idx <= len do
        if clean:sub(idx, idx) == "\n" then
            table.insert(tokens, "\n")
            idx = idx + 1
        else
            local ws, we = clean:find("[ \t]+", idx)
            local ns = clean:find("[\n \t]", idx)
            if ws == idx then
                idx = we + 1
            else
                local word_end = ns and (ns - 1) or len
                table.insert(tokens, clean:sub(idx, word_end))
                idx = word_end + 1
            end
        end
    end

    local function joinRange(s_i, e_i)
        local parts = {}
        for i = s_i, e_i do
            local tok = tokens[i]
            if tok == "\n" then
                table.insert(parts, "\n")
            else
                if #parts > 0 and parts[#parts] ~= "\n" then
                    table.insert(parts, " ")
                end
                table.insert(parts, tok)
            end
        end
        return table.concat(parts):gsub("^%s+", ""):gsub("%s+$", "")
    end

    local pages = {}
    local pos = 1
    local page_guard = 0
    local max_tokens_per_page = 110
    while pos <= #tokens and page_guard < 10 do
        page_guard = page_guard + 1
        while pos <= #tokens and tokens[pos] == "\n" do
            pos = pos + 1
        end
        if pos > #tokens then break end

        local lo = pos
        local hi = math.min(#tokens, pos + max_tokens_per_page)
        local best = pos
        while lo <= hi do
            local mid = math.floor((lo + hi) / 2)
            local chunk = joinRange(pos, mid)
            local h = TextBoxWidget:new{ text = chunk, face = face, width = box_text_w }:getSize().h
            if h <= page_h then
                best = mid
                lo = mid + 1
            else
                hi = mid - 1
            end
        end
        local final_chunk = joinRange(pos, best)
        if final_chunk ~= "" then
            table.insert(pages, final_chunk)
        end
        pos = best + 1
    end

    return (#pages > 0) and pages or { clean }
end

local function measureVerticalItemsH(items, w, bdr, pad)
    local copy = { align = items.align or "left" }
    for _, v in ipairs(items) do
        table.insert(copy, v)
    end
    return FrameContainer:new{
        width = w,
        bordersize = bdr,
        padding = pad,
        VerticalGroup:new(copy),
    }:getSize().h
end

local function appendPagedNotes(items, modal_self, desc_str, inner_w, avail_h, onPageChange)
    if type(desc_str) ~= "string" or desc_str == "" or avail_h < 56 then
        return 1
    end
    local note_face = Font:getFace("cfont", 14)
    local hdr_lbl = TextWidget:new{
        text = "NOTES",
        face = Font:getFace("smallinfofont", 12),
        bold = true,
    }
    local hdr_h = hdr_lbl:getSize().h
    local max_single_h = math.max(36, avail_h - hdr_h - 14)
    local arrow_col_w = 54
    local side_gap = 8
    local notes_box_w = inner_w - arrow_col_w - side_gap
    local notes_box_h = math.max(84, avail_h - hdr_h - 14)
    local box_inner_w = math.max(80, notes_box_w - 18)
    local box_inner_h = math.max(60, notes_box_h - 18)

    -- Cache pages once per modal open so Up/Down taps never stall re-measuring text
    if not modal_self._cached_note_pages then
        modal_self._cached_note_pages = paginateModalNotes(
            desc_str,
            inner_w,
            box_inner_w,
            note_face,
            max_single_h,
            box_inner_h
        )
    end
    local pages = modal_self._cached_note_pages
    if #pages == 0 then
        return 1
    end
    local page_idx = math.max(1, math.min(modal_self.note_page or 1, #pages))

    table.insert(items, vspace(8))
    if #pages == 1 then
        table.insert(items, hdr_lbl)
        table.insert(items, TextBoxWidget:new{
            text = pages[1],
            face = note_face,
            width = inner_w,
        })
        return 1
    end

    -- Multi-page mode: fixed-height rectangular notes box + tall side Up/Down arrows with centered counter
    table.insert(items, hdr_lbl)
    table.insert(items, vspace(4))

    local page_tb = TextBoxWidget:new{
        text = pages[page_idx],
        face = note_face,
        width = box_inner_w,
    }
    local tb_h = page_tb:getSize().h
    local left_rect = FrameContainer:new{
        width = notes_box_w,
        height = notes_box_h,
        bordersize = Size.border.thin,
        radius = 5,
        background = Blitbuffer.COLOR_WHITE,
        padding = 8,
        VerticalGroup:new{
            align = "left",
            LeftContainer:new{
                dimen = Geom:new{ w = box_inner_w, h = tb_h },
                page_tb,
            },
            vspace(math.max(0, box_inner_h - tb_h)),
        },
    }

    local lbl_h = 22
    local arrow_gap = 4
    local arrows_total_h = math.max(56, notes_box_h - lbl_h - arrow_gap * 2)
    local arrow_h = math.floor(arrows_total_h / 2)
    local bot_arrow_h = arrows_total_h - arrow_h

    local function makeArrowRect(dir, h, enabled, cb)
        local bdr = enabled and Size.border.default or Size.border.thin
        local bg = enabled and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY_E
        local icon = ImageWidget:new{
            file = ICON_DIR .. string.format("arrow_%s_%s.png", dir, enabled and "on" or "off"),
            width = 22,
            height = 22,
            alpha = true,
        }
        return TouchBox:new{
            callback = enabled and cb or nil,
            FrameContainer:new{
                width = arrow_col_w,
                height = h,
                bordersize = bdr,
                radius = 5,
                background = bg,
                padding = 0,
                CenterContainer:new{
                    dimen = Geom:new{ w = arrow_col_w - bdr * 2, h = h - bdr * 2 },
                    icon,
                },
            },
        }
    end

    local up_rect = makeArrowRect("up", arrow_h, page_idx > 1, function()
        onPageChange(page_idx - 1)
    end)
    local page_counter = CenterContainer:new{
        dimen = Geom:new{ w = arrow_col_w, h = lbl_h },
        TextWidget:new{
            text = string.format("%d / %d", page_idx, #pages),
            face = Font:getFace("smallinfofont", 12),
            bold = true,
        },
    }
    local down_rect = makeArrowRect("down", bot_arrow_h, page_idx < #pages, function()
        onPageChange(page_idx + 1)
    end)

    local arrow_col = VerticalGroup:new{
        align = "center",
        up_rect,
        vspace(arrow_gap),
        page_counter,
        vspace(arrow_gap),
        down_rect,
    }

    table.insert(items, HorizontalGroup:new{
        align = "top",
        left_rect,
        HorizontalSpan:new{ width = side_gap },
        arrow_col,
    })

    return page_idx
end

-- Event detail modal dialog
local EventDetailModal = InputContainer:extend{
    name = "kindledesk_event_detail",
    modal = true,
}

function EventDetailModal:init()
    self.note_page = 1
    local scr_w, scr_h = Screen:getWidth(), Screen:getHeight()
    self._scr_w = scr_w
    self._scr_h = scr_h

    if Device:isTouchDevice() then
        self.ges_events.TapClose = {
            GestureRange:new{
                ges = "tap",
                range = Geom:new{
                    x = 0, y = 0,
                    w = scr_w,
                    h = scr_h,
                },
            },
        }
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:buildUI()
end

function EventDetailModal:buildUI()
    local w = math.min(self._scr_w - 48, 560)
    local pad = 18
    local inner_w = w - pad * 2
    local ev = type(self.event) == "table" and self.event or {}
    local icon_file, cal_name = sourceMeta(ev.source)

    local cat_pill = FrameContainer:new{
        bordersize = Size.border.thin,
        radius = Size.radius.button,
        background = Blitbuffer.COLOR_GRAY_E,
        padding_left = 10,
        padding_right = 14,
        padding_top = 5,
        padding_bottom = 5,
        HorizontalGroup:new{
            align = "center",
            ImageWidget:new{
                file = ICON_DIR .. icon_file,
                width = 18,
                height = 18,
                alpha = true,
            },
            HorizontalSpan:new{ width = 8 },
            TextWidget:new{
                text = cal_name,
                face = Font:getFace("cfont", 15),
                bold = true,
            },
        },
    }

    local title_str = type(ev.title) == "string" and ev.title ~= "" and ev.title or "(No title)"
    local when_str = type(ev.date) == "string" and ev.date or ""
    if ev.allDay == true then
        when_str = when_str .. "  |  All Day"
    elseif type(ev.startTime) == "string" and ev.startTime ~= "" then
        local et = type(ev.endTime) == "string" and ev.endTime or ""
        when_str = when_str .. "  |  " .. ev.startTime .. " - " .. et
    end
    local loc_str = type(ev.location) == "string" and ev.location or ""
    local desc_str = type(ev.description) == "string" and ev.description or ""

    local base_items = {
        align = "left",
        cat_pill,
        vspace(10),
        TextBoxWidget:new{
            text = title_str,
            face = Font:getFace("cfont", 19),
            bold = true,
            width = inner_w,
        },
        vspace(6),
        LineWidget:new{
            dimen = Geom:new{ w = inner_w, h = Size.line.thin },
            background = Blitbuffer.COLOR_GRAY,
        },
        vspace(8),
        TextWidget:new{
            text = "WHEN",
            face = Font:getFace("smallinfofont", 12),
            bold = true,
        },
        TextBoxWidget:new{
            text = when_str,
            face = Font:getFace("cfont", 15),
            width = inner_w,
        },
    }

    if loc_str ~= "" then
        table.insert(base_items, vspace(8))
        table.insert(base_items, TextWidget:new{
            text = "WHERE",
            face = Font:getFace("smallinfofont", 12),
            bold = true,
        })
        table.insert(base_items, TextBoxWidget:new{
            text = loc_str,
            face = Font:getFace("cfont", 15),
            width = inner_w,
        })
    end

    local close_btn = TouchBox:new{
        callback = function() self:onClose() end,
        FrameContainer:new{
            width = inner_w,
            bordersize = Size.border.thick,
            radius = Size.radius.button,
            background = Blitbuffer.COLOR_WHITE,
            padding_top = 8,
            padding_bottom = 8,
            padding_left = 0,
            padding_right = 0,
            CenterContainer:new{
                dimen = Geom:new{ w = inner_w - Size.border.thick * 2, h = 24 },
                TextWidget:new{
                    text = _("Close"),
                    face = Font:getFace("cfont", 16),
                    bold = true,
                },
            },
        },
    }

    local base_h = measureVerticalItemsH(base_items, w, Size.border.thick, pad) + close_btn:getSize().h + 14

    local avail_notes_h = (self._scr_h - 32) - base_h
    self.note_page = appendPagedNotes(base_items, self, desc_str, inner_w, avail_notes_h, function(next_p)
        self.note_page = next_p
        self:buildUI()
        UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    end)

    table.insert(base_items, vspace(14))
    table.insert(base_items, close_btn)

    self.card = FrameContainer:new{
        width = w,
        bordersize = Size.border.thick,
        radius = Size.radius.window,
        padding = pad,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new(base_items),
    }

    self[1] = CenterContainer:new{
        dimen = Geom:new{ w = self._scr_w, h = self._scr_h },
        self.card,
    }
end

function EventDetailModal:onShow()
    UIManager:setDirty(self, function()
        return "ui", self.card.dimen
    end)
    return true
end

function EventDetailModal:onCloseWidget()
    UIManager:setDirty("all", function()
        return "ui", self.card.dimen
    end)
end

function EventDetailModal:onClose()
    UIManager:close(self)
    return true
end

function EventDetailModal:onTapClose(arg, ges)
    if self.card and self.card.dimen and ges.pos:notIntersectWith(self.card.dimen) then
        self:onClose()
        return true
    end
    return false
end

local QUADRANT_META = {
    [1] = { code = "Q1", title = "Urgent & Important", sub = "High priority", dark = true },
    [2] = { code = "Q2", title = "Not Urgent & Important", sub = "Medium priority", dark = false },
    [3] = { code = "Q3", title = "Urgent & Unimportant", sub = "Low priority", dark = false },
    [4] = { code = "Q4", title = "Not Urgent & Unimportant", sub = "No priority", dark = false },
}

-- Task detail modal with Mark Done action
local TaskDetailModal = InputContainer:extend{
    name = "kindledesk_task_detail",
    modal = true,
}

function TaskDetailModal:init()
    self.is_saving = false
    self.err_msg = nil
    self.note_page = 1
    local scr_w, scr_h = Screen:getWidth(), Screen:getHeight()
    self._scr_w = scr_w
    self._scr_h = scr_h

    if Device:isTouchDevice() then
        self.ges_events.TapClose = {
            GestureRange:new{
                ges = "tap",
                range = Geom:new{ x = 0, y = 0, w = scr_w, h = scr_h },
            },
        }
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:buildUI()
end

function TaskDetailModal:buildUI()
    local w = math.min(self._scr_w - 48, 560)
    local pad = 18
    local inner_w = w - pad * 2
    local t = type(self.task) == "table" and self.task or {}
    local q = QUADRANT_META[t.quadrant] or QUADRANT_META[4]
    local proj = (type(t.projectName) == "string" and t.projectName ~= "") and t.projectName or "Tasks"
    local title_str = (type(t.title) == "string" and t.title ~= "") and t.title or "(Untitled)"
    local due_str = (type(t.dueDate) == "string" and t.dueDate ~= "") and formatHumanDate(t.dueDate, "%a, %d %b %Y") or "No due date"
    local desc_str = type(t.content) == "string" and t.content or ""
    local tags_str = ""
    if type(t.tags) == "table" and #t.tags > 0 then
        tags_str = "#" .. table.concat(t.tags, "  #")
    end

    local q_bg = q.dark and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_E
    local q_fg = q.dark and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
    local q_txt = TextWidget:new{
        text = q.title,
        face = Font:getFace("smallinfofont", 12),
        bold = true,
        fgcolor = q_fg,
        bgcolor = q_bg,
    }
    local p_txt = TextWidget:new{
        text = proj,
        face = Font:getFace("smallinfofont", 12),
        bold = true,
    }
    local pill_h = 26
    local q_badge_w = q_txt:getSize().w + 22
    local p_badge_w = p_txt:getSize().w + 22
    local q_badge = FrameContainer:new{
        width = q_badge_w,
        height = pill_h,
        bordersize = Size.border.thin,
        radius = Size.radius.button,
        background = q_bg,
        padding = 0,
        CenterContainer:new{
            dimen = Geom:new{ w = q_badge_w - 2, h = pill_h - 2 },
            q_txt,
        },
    }
    local p_badge = FrameContainer:new{
        width = p_badge_w,
        height = pill_h,
        bordersize = Size.border.thin,
        radius = Size.radius.button,
        background = Blitbuffer.COLOR_WHITE,
        padding = 0,
        CenterContainer:new{
            dimen = Geom:new{ w = p_badge_w - 2, h = pill_h - 2 },
            p_txt,
        },
    }
    local badge_gap = math.max(8, inner_w - q_badge_w - p_badge_w)
    local badge_row = HorizontalGroup:new{
        align = "center",
        q_badge,
        HorizontalSpan:new{ width = badge_gap },
        p_badge,
    }

    local items = {
        align = "left",
        badge_row,
        vspace(10),
        TextBoxWidget:new{
            text = title_str,
            face = Font:getFace("cfont", 19),
            bold = true,
            width = inner_w,
        },
        vspace(6),
        LineWidget:new{
            dimen = Geom:new{ w = inner_w, h = Size.line.thin },
            background = Blitbuffer.COLOR_GRAY,
        },
        vspace(8),
        TextWidget:new{
            text = "DUE: " .. due_str,
            face = Font:getFace("smallinfofont", 13),
            bold = true,
            max_width = inner_w,
        },
    }
    if tags_str ~= "" then
        table.insert(items, vspace(4))
        table.insert(items, TextWidget:new{
            text = "TAGS: " .. tags_str,
            face = Font:getFace("smallinfofont", 12),
            max_width = inner_w,
        })
    end
    if self.err_msg then
        table.insert(items, vspace(8))
        table.insert(items, TextBoxWidget:new{
            text = "Error: " .. tostring(self.err_msg),
            face = Font:getFace("smallinfofont", 12),
            width = inner_w,
        })
    end

    local btn_w_l = math.floor((inner_w - 12) / 2)
    local btn_w_r = inner_w - 12 - btn_w_l
    local done_lbl = self.is_saving and "Completing..." or "Mark Done"
    local done_btn = TouchBox:new{
        callback = (not self.is_saving) and function()
            self:handleComplete()
        end or nil,
        FrameContainer:new{
            width = btn_w_l,
            bordersize = Size.border.thick,
            radius = Size.radius.button,
            background = Blitbuffer.COLOR_BLACK,
            padding_top = 8,
            padding_bottom = 8,
            padding_left = 0,
            padding_right = 0,
            CenterContainer:new{
                dimen = Geom:new{ w = btn_w_l - Size.border.thick * 2, h = 24 },
                TextWidget:new{
                    text = done_lbl,
                    face = Font:getFace("cfont", 15),
                    bold = true,
                    fgcolor = Blitbuffer.COLOR_WHITE,
                    bgcolor = Blitbuffer.COLOR_BLACK,
                },
            },
        },
    }
    local close_btn = TouchBox:new{
        callback = function() self:onClose() end,
        FrameContainer:new{
            width = btn_w_r,
            bordersize = Size.border.thick,
            radius = Size.radius.button,
            background = Blitbuffer.COLOR_WHITE,
            padding_top = 8,
            padding_bottom = 8,
            padding_left = 0,
            padding_right = 0,
            CenterContainer:new{
                dimen = Geom:new{ w = btn_w_r - Size.border.thick * 2, h = 24 },
                TextWidget:new{
                    text = "Close",
                    face = Font:getFace("cfont", 15),
                    bold = true,
                },
            },
        },
    }

    local base_h = measureVerticalItemsH(items, w, Size.border.thick, pad) + math.max(done_btn:getSize().h, close_btn:getSize().h) + 14

    local avail_notes_h = (self._scr_h - 32) - base_h
    self.note_page = appendPagedNotes(items, self, desc_str, inner_w, avail_notes_h, function(next_p)
        self.note_page = next_p
        self:buildUI()
        UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    end)

    table.insert(items, vspace(14))
    table.insert(items, HorizontalGroup:new{
        align = "center",
        done_btn,
        HorizontalSpan:new{ width = 12 },
        close_btn,
    })

    self.card = FrameContainer:new{
        width = w,
        bordersize = Size.border.thick,
        radius = Size.radius.window,
        padding = pad,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new(items),
    }
    self[1] = CenterContainer:new{
        dimen = Geom:new{ w = self._scr_w, h = self._scr_h },
        self.card,
    }
end

function TaskDetailModal:handleComplete()
    if self.is_saving or not self.onComplete then return end
    self.is_saving = true
    self.err_msg = nil
    self:buildUI()
    UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    UIManager:forceRePaint()

    UIManager:scheduleIn(0.05, function()
        self.onComplete(self.task, function(ok, err)
            if ok then
                self:onClose()
            else
                self.is_saving = false
                self.err_msg = err or "Failed to complete task"
                self:buildUI()
                UIManager:setDirty(self, function() return "ui", self.card.dimen end)
            end
        end)
    end)
end

function TaskDetailModal:onShow()
    UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    return true
end

function TaskDetailModal:onCloseWidget()
    UIManager:setDirty("all", function() return "ui", self.card.dimen end)
end

function TaskDetailModal:onClose()
    UIManager:close(self)
    return true
end

function TaskDetailModal:onTapClose(arg, ges)
    if self.card and self.card.dimen and ges.pos:notIntersectWith(self.card.dimen) then
        self:onClose()
        return true
    end
    return false
end

-- Paged list modal for all tasks inside one Eisenhower quadrant
local QuadrantListModal = InputContainer:extend{
    name = "kindledesk_quadrant_list",
    modal = true,
}

function QuadrantListModal:init()
    self.page = self.page or 1
    local scr_w, scr_h = Screen:getWidth(), Screen:getHeight()
    self._scr_w = scr_w
    self._scr_h = scr_h
    if Device:isTouchDevice() then
        self.ges_events.TapClose = {
            GestureRange:new{
                ges = "tap",
                range = Geom:new{ x = 0, y = 0, w = scr_w, h = scr_h },
            },
        }
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:buildUI()
end

function QuadrantListModal:buildUI()
    local q = QUADRANT_META[self.quadrant] or QUADRANT_META[1]
    local tasks = self.getTasks and self.getTasks(self.quadrant) or {}
    local per_page = 7
    local total_pages = math.max(1, math.ceil(#tasks / per_page))
    if self.page > total_pages then self.page = total_pages end

    local w = math.min(self._scr_w - 48, 600)
    local pad = 16
    local inner_w = w - pad * 2
    local items = {
        align = "left",
        TextWidget:new{
            text = string.format("%s (%d)", q.title, #tasks),
            face = Font:getFace("cfont", 18),
            bold = true,
            max_width = inner_w,
        },
        vspace(2),
        TextWidget:new{
            text = q.sub,
            face = Font:getFace("smallinfofont", 12),
        },
        vspace(6),
        LineWidget:new{
            dimen = Geom:new{ w = inner_w, h = Size.line.medium },
            background = Blitbuffer.COLOR_BLACK,
        },
        vspace(8),
    }

    if #tasks == 0 then
        table.insert(items, FrameContainer:new{
            width = inner_w,
            bordersize = Size.border.thin,
            radius = 6,
            background = Blitbuffer.COLOR_GRAY_E,
            padding = 12,
            LeftContainer:new{
                dimen = Geom:new{ w = inner_w - 26, h = 20 },
                TextWidget:new{
                    text = "No tasks in this quadrant.",
                    face = Font:getFace("cfont", 14),
                },
            },
        })
    else
        local s_idx = (self.page - 1) * per_page + 1
        local e_idx = math.min(#tasks, s_idx + per_page - 1)
        local today_str = os.date("%Y-%m-%d")
        local tom_str = shiftDate(today_str, 1)
        for idx = s_idx, e_idx do
            local t = tasks[idx]
            local badge = formatDueBadge(t, today_str, tom_str)
            local due = badge and ("  [" .. badge .. "]") or ""
            local row_inner_w = inner_w - 22
            local row_txt = TextWidget:new{
                text = (t.title or "(Untitled)") .. due,
                face = Font:getFace("cfont", 14),
                bold = true,
                max_width = row_inner_w,
            }
            table.insert(items, TouchBox:new{
                revert_flash = true,
                callback = function()
                    self:onClose()
                    if self.onSelectTask then
                        self.onSelectTask(t)
                    end
                end,
                FrameContainer:new{
                    width = inner_w,
                    bordersize = Size.border.thin,
                    radius = 5,
                    background = Blitbuffer.COLOR_WHITE,
                    padding_left = 10,
                    padding_right = 10,
                    padding_top = 7,
                    padding_bottom = 7,
                    LeftContainer:new{
                        dimen = Geom:new{ w = row_inner_w, h = row_txt:getSize().h },
                        row_txt,
                    },
                },
            })
            if idx < e_idx then
                table.insert(items, vspace(6))
            end
        end
    end

    local footer_items = { align = "center" }
    if total_pages > 1 then
        table.insert(footer_items, makeChipButton("< Prev", 10, 4, 13, false, self.page > 1, function()
            self.page = self.page - 1
            self:buildUI()
            UIManager:setDirty(self, function() return "ui", self.card.dimen end)
        end))
        table.insert(footer_items, HorizontalSpan:new{ width = 10 })
        table.insert(footer_items, TextWidget:new{
            text = string.format("%d / %d", self.page, total_pages),
            face = Font:getFace("smallinfofont", 13),
            bold = true,
        })
        table.insert(footer_items, HorizontalSpan:new{ width = 10 })
        table.insert(footer_items, makeChipButton("Next >", 10, 4, 13, false, self.page < total_pages, function()
            self.page = self.page + 1
            self:buildUI()
            UIManager:setDirty(self, function() return "ui", self.card.dimen end)
        end))
        table.insert(footer_items, HorizontalSpan:new{ width = 16 })
    end
    table.insert(footer_items, makeChipButton("Close", 14, 5, 14, true, true, function()
        self:onClose()
    end, true))

    table.insert(items, vspace(12))
    table.insert(items, CenterContainer:new{
        dimen = Geom:new{ w = inner_w, h = 34 },
        HorizontalGroup:new(footer_items),
    })

    self.card = FrameContainer:new{
        width = w,
        bordersize = Size.border.thick,
        radius = Size.radius.window,
        padding = pad,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new(items),
    }
    self[1] = CenterContainer:new{
        dimen = Geom:new{ w = self._scr_w, h = self._scr_h },
        self.card,
    }
end

function QuadrantListModal:onShow()
    UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    return true
end

function QuadrantListModal:onCloseWidget()
    UIManager:setDirty("all", function() return "ui", self.card.dimen end)
end

function QuadrantListModal:onClose()
    UIManager:close(self)
    return true
end

function QuadrantListModal:onTapClose(arg, ges)
    if self.card and self.card.dimen and ges.pos:notIntersectWith(self.card.dimen) then
        self:onClose()
        return true
    end
    return false
end

-- Habit Detail & Check-in Modal
local HabitDetailModal = InputContainer:extend{
    name = "kindledesk_habit_detail_modal",
}

function HabitDetailModal:init()
    self._scr_w = Screen:getWidth()
    self._scr_h = Screen:getHeight()
    self.is_saving = false
    self.err_msg = nil
    self.ges_events = {
        TapClose = {
            GestureRange:new{
                ges = "tap",
                range = Geom:new{ x = 0, y = 0, w = self._scr_w, h = self._scr_h },
            },
        },
    }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:buildUI()
end

function HabitDetailModal:buildUI()
    local h = self.habit or {}
    local w = math.min(540, self._scr_w - 40)
    local pad = 18
    local inner_w = w - pad * 2 - Size.border.thick * 2
    local is_done = (h.completedToday == true)
    local is_real = (h.type == "Real")
    local goal = tonumber(h.goal) or 1
    local step = tonumber(h.step) or 1
    local val = tonumber(h.todayValue) or 0
    local unit = (type(h.unit) == "string" and h.unit ~= "") and h.unit or "Count"
    local sec_str = (type(h.sectionName) == "string" and h.sectionName ~= "") and h.sectionName or "Habits"

    local status_badge = FrameContainer:new{
        bordersize = Size.border.thin,
        radius = 4,
        background = is_done and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_E,
        padding_left = 8,
        padding_right = 8,
        padding_top = 3,
        padding_bottom = 3,
        TextWidget:new{
            text = is_done and "DONE TODAY" or (h.dueToday ~= false and "DUE TODAY" or "OFF SCHEDULE"),
            face = Font:getFace("smallinfofont", 11),
            bold = true,
            fgcolor = is_done and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK,
            bgcolor = is_done and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_E,
        },
    }
    local sec_badge = FrameContainer:new{
        bordersize = Size.border.thin,
        radius = 4,
        background = Blitbuffer.COLOR_WHITE,
        padding_left = 8,
        padding_right = 8,
        padding_top = 3,
        padding_bottom = 3,
        TextWidget:new{
            text = sec_str,
            face = Font:getFace("smallinfofont", 11),
            bold = true,
            max_width = math.max(80, inner_w - status_badge:getSize().w - 24),
        },
    }
    local badge_gap = math.max(8, inner_w - status_badge:getSize().w - sec_badge:getSize().w)

    local prog_txt
    if is_real then
        prog_txt = string.format("TODAY: %s / %s %s   |   Total check-ins: %d", fmtHabitNum(val), fmtHabitNum(goal), unit, tonumber(h.totalCheckIns) or 0)
    else
        prog_txt = string.format("TODAY: %s   |   Total check-ins: %d", is_done and "Completed" or "Not completed yet", tonumber(h.totalCheckIns) or 0)
    end

    local items = {
        align = "left",
        HorizontalGroup:new{
            align = "center",
            status_badge,
            HorizontalSpan:new{ width = badge_gap },
            sec_badge,
        },
        vspace(10),
        TextBoxWidget:new{
            text = h.name or "(Habit)",
            face = Font:getFace("cfont", 19),
            bold = true,
            width = inner_w,
        },
        vspace(6),
        LineWidget:new{
            dimen = Geom:new{ w = inner_w, h = Size.line.thin },
            background = Blitbuffer.COLOR_GRAY,
        },
        vspace(8),
        TextWidget:new{
            text = prog_txt,
            face = Font:getFace("smallinfofont", 13),
            bold = true,
            max_width = inner_w,
        },
        vspace(8),
        HorizontalGroup:new{
            align = "center",
            TextWidget:new{
                text = "THIS WEEK:  ",
                face = Font:getFace("smallinfofont", 11),
                bold = true,
                fgcolor = Blitbuffer.COLOR_GRAY_3,
            },
            buildHabitWeekStrip(h.weekDays or h.last7, h.todayWeekdayIdx, 28, 22, 5, 11),
        },
    }

    if type(h.encouragement) == "string" and h.encouragement ~= "" then
        table.insert(items, vspace(8))
        table.insert(items, TextBoxWidget:new{
            text = h.encouragement,
            face = Font:getFace("cfont", 13),
            width = inner_w,
        })
    end

    if self.err_msg then
        table.insert(items, vspace(8))
        table.insert(items, TextBoxWidget:new{
            text = "Error: " .. tostring(self.err_msg),
            face = Font:getFace("smallinfofont", 12),
            width = inner_w,
        })
    end

    local btn_row = { align = "center" }
    local gap = 10
    if not is_done and is_real then
        local w3 = math.floor((inner_w - gap * 2) / 3)
        local w3_r = inner_w - gap * 2 - w3 * 2
        local next_val = math.min(goal, val + step)
        local step_done = (next_val >= goal)
        table.insert(btn_row, makeModalButton(
            self.is_saving and "..." or ("+" .. fmtHabitNum(step)),
            w3, false, not self.is_saving,
            function()
                self:submitCheckin({
                    value = next_val,
                    goal = goal,
                    status = step_done and 2 or 0,
                    stamp = h.todayStamp,
                    checkinId = h.checkinId,
                })
            end
        ))
        table.insert(btn_row, HorizontalSpan:new{ width = gap })
        table.insert(btn_row, makeModalButton(
            self.is_saving and "Saving..." or "Complete",
            w3, true, not self.is_saving,
            function()
                self:submitCheckin({
                    value = goal,
                    goal = goal,
                    status = 2,
                    stamp = h.todayStamp,
                    checkinId = h.checkinId,
                })
            end
        ))
        table.insert(btn_row, HorizontalSpan:new{ width = gap })
        table.insert(btn_row, makeModalButton("Close", w3_r, false, true, function() self:onClose() end))
    else
        local w_l = math.floor((inner_w - 12) / 2)
        local w_r = inner_w - 12 - w_l
        local act_lbl = self.is_saving and "Saving..." or (is_done and "Undo Today" or "Check In")
        table.insert(btn_row, makeModalButton(
            act_lbl,
            w_l, not is_done, not self.is_saving,
            function()
                self:submitCheckin({
                    value = is_done and 0 or goal,
                    goal = goal,
                    status = is_done and 0 or 2,
                    stamp = h.todayStamp,
                    checkinId = h.checkinId,
                })
            end
        ))
        table.insert(btn_row, HorizontalSpan:new{ width = 12 })
        table.insert(btn_row, makeModalButton("Close", w_r, false, true, function() self:onClose() end))
    end

    table.insert(items, vspace(14))
    table.insert(items, HorizontalGroup:new(btn_row))

    self.card = FrameContainer:new{
        width = w,
        bordersize = Size.border.thick,
        radius = Size.radius.window,
        padding = pad,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new(items),
    }
    self[1] = CenterContainer:new{
        dimen = Geom:new{ w = self._scr_w, h = self._scr_h },
        self.card,
    }
end

function HabitDetailModal:submitCheckin(opts)
    if self.is_saving or not self.onCheckin then return end
    self.is_saving = true
    self.err_msg = nil
    self:buildUI()
    UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    UIManager:forceRePaint()

    UIManager:scheduleIn(0.05, function()
        self.onCheckin(self.habit, opts, function(ok, err)
            if ok then
                self:onClose()
            else
                self.is_saving = false
                self.err_msg = err or "Failed to update habit"
                self:buildUI()
                UIManager:setDirty(self, function() return "ui", self.card.dimen end)
            end
        end)
    end)
end

function HabitDetailModal:onShow()
    UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    return true
end

function HabitDetailModal:onCloseWidget()
    UIManager:setDirty("all", function() return "ui", self.card.dimen end)
end

function HabitDetailModal:onClose()
    UIManager:close(self)
    return true
end

function HabitDetailModal:onTapClose(arg, ges)
    if self.card and self.card.dimen and ges.pos:notIntersectWith(self.card.dimen) then
        self:onClose()
        return true
    end
    return false
end

-- Top Quick-Settings Panel (Brightness, Wi-Fi / Flight Mode, Screen Refresh, Kindle Settings)
local QuickPanelModal = InputContainer:extend{
    name = "kindledesk_quick_panel",
}

local function readKindleWifiState()
    local is_online = false
    local wifi_on = true
    if NetworkMgr then
        local ok_o, o = pcall(function() return NetworkMgr:isOnline() end)
        if ok_o then is_online = (o == true) end
        if NetworkMgr.isWifiOn then
            local ok_w, w = pcall(function() return NetworkMgr:isWifiOn() end)
            if ok_w then wifi_on = (w == true) end
        end
    end
    if Device:isKindle() then
        local ok_p, f = pcall(io.popen, "lipc-get-prop com.lab126.cmd wirelessEnable 2>/dev/null")
        if ok_p and f then
            local out = f:read("*a") or ""
            f:close()
            local val = out:match("(%d+)")
            if val ~= nil then
                wifi_on = (val == "1")
            end
        end
    end
    return is_online, wifi_on
end

function QuickPanelModal:init()
    self._scr_w = Screen:getWidth()
    self._scr_h = Screen:getHeight()
    self.wifi_busy = false
    self.ges_events = {
        TapClose = {
            GestureRange:new{
                ges = "tap",
                range = Geom:new{ x = 0, y = 0, w = self._scr_w, h = self._scr_h },
            },
        },
        SwipeUpClose = {
            GestureRange:new{
                ges = "swipe",
                range = Geom:new{ x = 0, y = 0, w = self._scr_w, h = self._scr_h },
            },
        },
    }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:buildUI()
end

function QuickPanelModal:buildUI()
    local w = math.min(580, self._scr_w - 24)
    local pad = 16
    local inner_w = w - pad * 2 - Size.border.thick * 2
    local is_online, wifi_on = readKindleWifiState()

    local close_btn = makeChipButton("Close", 14, 6, 13, true, true, function()
        self:onClose()
    end, true)

    local hdr_lbl = TextWidget:new{
        text = "Quick Panel & Settings",
        face = Font:getFace("cfont", 17),
        bold = true,
    }
    local hdr_gap = math.max(8, inner_w - hdr_lbl:getSize().w - close_btn:getSize().w)

    -- Row 1: Wi-Fi / Flight Mode
    local net_status
    if self.wifi_busy then
        net_status = "Wi-Fi: Connecting..."
    elseif not wifi_on then
        net_status = "Flight Mode: ON (Wi-Fi Off)"
    elseif is_online then
        net_status = "Wi-Fi: Connected"
    else
        net_status = "Wi-Fi: On (Waiting for network)"
    end

    local wifi_on_btn = makeChipButton(
        self.wifi_busy and "Connecting..." or (is_online and "Wi-Fi Ready" or "Enable Wi-Fi"),
        12, 7, 13, true,
        not self.wifi_busy and not is_online,
        function()
            self.wifi_busy = true
            self:buildUI()
            UIManager:setDirty(self, function() return "ui", self.card.dimen end)
            UIManager:forceRePaint()
            UIManager:scheduleIn(0.05, function()
                if Device:isKindle() then
                    pcall(os.execute, "lipc-set-prop com.lab126.cmd wirelessEnable 1 >/dev/null 2>&1")
                end
                if NetworkMgr and NetworkMgr.turnOnWifi then
                    pcall(function() NetworkMgr:turnOnWifi() end)
                end
                UIManager:scheduleIn(2.5, function()
                    self.wifi_busy = false
                    if UIManager:isWidgetShown(self) then
                        self:buildUI()
                        UIManager:setDirty(self, function() return "ui", self.card.dimen end)
                    end
                end)
            end)
        end,
        is_online
    )

    local flight_btn = makeChipButton(
        "Flight Mode",
        12, 7, 13, false,
        not self.wifi_busy and wifi_on,
        function()
            if Device:isKindle() then
                pcall(os.execute, "lipc-set-prop com.lab126.cmd wirelessEnable 0 >/dev/null 2>&1")
            elseif NetworkMgr and NetworkMgr.turnOffWifi then
                pcall(function() NetworkMgr:turnOffWifi() end)
            end
            UIManager:scheduleIn(0.4, function()
                if UIManager:isWidgetShown(self) then
                    self:buildUI()
                    UIManager:setDirty(self, function() return "ui", self.card.dimen end)
                end
            end)
        end,
        not wifi_on
    )

    local net_btns = HorizontalGroup:new{
        align = "center",
        wifi_on_btn,
        HorizontalSpan:new{ width = 6 },
        flight_btn,
    }
    local net_txt_w = TextWidget:new{
        text = net_status,
        face = Font:getFace("smallinfofont", 12),
        bold = true,
        max_width = math.max(100, inner_w - net_btns:getSize().w - 10),
    }
    local net_gap = math.max(6, inner_w - net_txt_w:getSize().w - net_btns:getSize().w)

    local items = {
        align = "left",
        HorizontalGroup:new{
            align = "center",
            hdr_lbl,
            HorizontalSpan:new{ width = hdr_gap },
            close_btn,
        },
        vspace(8),
        LineWidget:new{
            dimen = Geom:new{ w = inner_w, h = Size.line.thin },
            background = Blitbuffer.COLOR_GRAY,
        },
        vspace(10),
        HorizontalGroup:new{
            align = "center",
            net_txt_w,
            HorizontalSpan:new{ width = net_gap },
            net_btns,
        },
    }

    -- Row 2: Brightness / Frontlight
    if Device:hasFrontlight() then
        local pd = Device:getPowerDevice()
        local fl_min = (pd and tonumber(pd.fl_min)) or 0
        local fl_max = (pd and tonumber(pd.fl_max)) or 24
        local cur_fl = (pd and pd.frontlightIntensity and tonumber(pd:frontlightIntensity())) or 0
        local function setFl(next_v)
            if not pd or not pd.setIntensity then return end
            local clamped = math.max(fl_min, math.min(fl_max, math.floor(next_v)))
            pcall(function() pd:setIntensity(clamped) end)
            self:buildUI()
            UIManager:setDirty(self, function() return "ui", self.card.dimen end)
        end

        local fl_lbl = TextWidget:new{
            text = string.format("Brightness: %d / %d", cur_fl, fl_max),
            face = Font:getFace("smallinfofont", 12),
            bold = true,
        }
        local fl_btns = HorizontalGroup:new{
            align = "center",
            makeChipButton("Off", 10, 7, 13, false, cur_fl > fl_min, function() setFl(fl_min) end),
            HorizontalSpan:new{ width = 6 },
            makeChipButton("-3", 10, 7, 13, false, cur_fl > fl_min, function() setFl(cur_fl - 3) end),
            HorizontalSpan:new{ width = 6 },
            makeChipButton("-1", 10, 7, 13, false, cur_fl > fl_min, function() setFl(cur_fl - 1) end),
            HorizontalSpan:new{ width = 6 },
            makeChipButton("+1", 10, 7, 13, false, cur_fl < fl_max, function() setFl(cur_fl + 1) end),
            HorizontalSpan:new{ width = 6 },
            makeChipButton("+3", 10, 7, 13, false, cur_fl < fl_max, function() setFl(cur_fl + 3) end),
            HorizontalSpan:new{ width = 6 },
            makeChipButton("Max", 10, 7, 13, false, cur_fl < fl_max, function() setFl(fl_max) end),
        }
        local fl_gap = math.max(6, inner_w - fl_lbl:getSize().w - fl_btns:getSize().w)
        table.insert(items, vspace(10))
        table.insert(items, HorizontalGroup:new{
            align = "center",
            fl_lbl,
            HorizontalSpan:new{ width = fl_gap },
            fl_btns,
        })
    end

    -- Row 3: Quick Actions (Sync, Screen Refresh, Rotate, Native Kindle Settings)
    local act_row = { align = "center" }
    local gap = 8
    local btn_w4 = math.floor((inner_w - gap * 3) / 4)
    local btn_w4_r = inner_w - gap * 3 - btn_w4 * 3

    table.insert(act_row, makeModalButton("Sync Now", btn_w4, true, true, function()
        self:onClose()
        if self.onRefreshNow then self.onRefreshNow() end
    end))
    table.insert(act_row, HorizontalSpan:new{ width = gap })
    table.insert(act_row, makeModalButton("Screen Flash", btn_w4, false, true, function()
        self:onClose()
        if self.onScreenRefresh then self.onScreenRefresh() end
    end))
    table.insert(act_row, HorizontalSpan:new{ width = gap })
    table.insert(act_row, makeModalButton("Rotate", btn_w4, false, true, function()
        self:onClose()
        if self.onRotate then self.onRotate() end
    end))
    table.insert(act_row, HorizontalSpan:new{ width = gap })
    table.insert(act_row, makeModalButton("All Settings", btn_w4_r, false, true, function()
        self:onClose()
        if self.onOpenKindleSettings then self.onOpenKindleSettings() end
    end))

    table.insert(items, vspace(12))
    table.insert(items, LineWidget:new{
        dimen = Geom:new{ w = inner_w, h = Size.line.thin },
        background = Blitbuffer.COLOR_GRAY,
    })
    table.insert(items, vspace(12))
    table.insert(items, HorizontalGroup:new(act_row))

    self.card = FrameContainer:new{
        width = w,
        bordersize = Size.border.thick,
        radius = Size.radius.window,
        padding = pad,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new(items),
    }
    self.card.overlap_offset = { math.floor((self._scr_w - w) / 2), 8 }
    self[1] = OverlapGroup:new{
        dimen = Geom:new{ w = self._scr_w, h = self._scr_h },
        self.card,
    }
end

function QuickPanelModal:onShow()
    UIManager:setDirty(self, function() return "ui", self.card.dimen end)
    return true
end

function QuickPanelModal:onCloseWidget()
    UIManager:setDirty("all", function() return "ui", self.card.dimen end)
end

function QuickPanelModal:onClose()
    UIManager:close(self)
    return true
end

function QuickPanelModal:onSwipeUpClose(arg, ges)
    if ges and ges.direction == "north" then
        self:onClose()
        return true
    end
    return false
end

function QuickPanelModal:onTapClose(arg, ges)
    if self.card and self.card.dimen and ges.pos:notIntersectWith(self.card.dimen) then
        self:onClose()
        return true
    end
    return false
end

-- Main Calendar Dashboard
local DashboardWidget = InputContainer:extend{
    name = "kindledesk_dashboard",
    covers_fullscreen = true,
}

local function getBatteryText()
    if Device:hasBattery() then
        local ok, cap = pcall(function()
            return Device:getPowerDevice():getCapacity()
        end)
        if ok and cap then
            return string.format("%d%%", cap)
        end
    end
    return ""
end

function DashboardWidget:init()
    self.active_tab = self.initial_tab or "today" -- "today" | "tomorrow" | "week" | "month" | "tasks" | "habits"
    self.selected_date = os.date("%Y-%m-%d")
    self.view_year = tonumber(os.date("%Y"))
    self.view_month = tonumber(os.date("%m"))
    self.is_syncing = false
    self.is_loading_tasks = false
    self.saving_habit_id = nil
    self.is_closing = false
    self.is_locked = false
    self.task_filters = { today = true, tomorrow = false, week7 = false, all = false }
    self.habit_filter = "today" -- "today" | "all"
    self.habit_page = 1

    -- Switch to Landscape before initial UI build if configured
    self._orig_rotation = (self.orig_rotation ~= nil) and self.orig_rotation or Screen:getRotationMode()
    if self.settings and self.settings:readSetting("default_landscape") ~= false then
        local landscape = Screen.DEVICE_ROTATED_CLOCKWISE or 1
        if Screen:getRotationMode() ~= landscape then
            pcall(function()
                Screen:setRotationMode(landscape)
                if UIManager.onRotation then
                    UIManager:onRotation()
                end
            end)
        end
    end

    self.width = Screen:getWidth()
    self.height = Screen:getHeight()
    self._by_date = nil
    self._last_sync_ymd = os.date("%Y-%m-%d")
    self._did_open_refresh = false

    self.ges_events = {
        TopPanelSwipe = {
            GestureRange:new{
                ges = "swipe",
                range = function()
                    return Geom:new{ x = 0, y = 0, w = self.width, h = 110 }
                end,
            },
        },
    }

    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end

    self:rebuildUI()
end

function DashboardWidget:onTopPanelSwipe(arg, ges)
    if self.is_locked then return false end
    if ges and ges.direction == "south" then
        self:openQuickPanel()
        return true
    end
    return false
end

function DashboardWidget:openQuickPanel()
    UIManager:show(QuickPanelModal:new{
        onRefreshNow = function()
            self:triggerManualRefresh()
        end,
        onScreenRefresh = function()
            UIManager:setDirty(self, "full")
        end,
        onRotate = function()
            self:toggleRotation()
        end,
        onOpenKindleSettings = function()
            if Device:isKindle() then
                pcall(os.execute, "lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.settings >/dev/null 2>&1 &")
            end
            self:onClose()
        end,
    })
end

function DashboardWidget:unscheduleHourlyNowMarker()
    if self._hourly_line_cb then
        UIManager:unschedule(self._hourly_line_cb)
        self._hourly_line_cb = nil
    end
end

function DashboardWidget:scheduleHourlyNowMarker()
    self:unscheduleHourlyNowMarker()
    if self.is_locked or self.is_closing then return end
    local now_t = os.date("*t")
    local secs = ((60 - (now_t.min or 0)) * 60) - (now_t.sec or 0)
    if secs < 60 then secs = secs + 3600 end
    self._hourly_line_cb = function()
        self._hourly_line_cb = nil
        if UIManager:isWidgetShown(self) and not self.is_locked and not self.is_closing then
            if self.active_tab == "today" and self.selected_date == os.date("%Y-%m-%d") then
                self:rebuildUI()
                UIManager:setDirty(self, "ui", self._body_region)
            end
            self:scheduleHourlyNowMarker()
        end
    end
    UIManager:scheduleIn(secs, self._hourly_line_cb)
end

function DashboardWidget:onShow()
    if G_reader_settings then
        self._prev_ss_type = G_reader_settings:readSetting("screensaver_type")
        self._prev_ss_msg = G_reader_settings:readSetting("screensaver_show_message")
        G_reader_settings:saveSetting("screensaver_type", "disable")
        G_reader_settings:saveSetting("screensaver_show_message", false)
    end
    UIManager:setDirty(self, "full")
    self:scheduleHourlyNowMarker()
    if not self._did_open_refresh then
        self._did_open_refresh = true
        UIManager:scheduleIn(0.3, function()
            if UIManager:isWidgetShown(self) and not self.is_locked and not self.is_closing then
                self:triggerManualRefresh()
            end
        end)
    end
    return true
end

function DashboardWidget:isLandscape()
    return self.width > self.height
end

function DashboardWidget:toggleRotation()
    local cur = Screen:getRotationMode()
    local upright = Screen.DEVICE_ROTATED_UPRIGHT or 0
    local landscape = Screen.DEVICE_ROTATED_CLOCKWISE or 1
    local target = (cur == landscape) and upright or landscape
    pcall(function()
        Screen:setRotationMode(target)
        if UIManager.onRotation then
            UIManager:onRotation()
        end
    end)
    if self.settings then
        self.settings:saveSetting("default_landscape", target == landscape)
        self.settings:flush()
    end
    self.width = Screen:getWidth()
    self.height = Screen:getHeight()
    self:rebuildUI()
    UIManager:setDirty(self, "full")
end

function DashboardWidget:onSuspend()
    self:unscheduleHourlyNowMarker()
    self.is_locked = true
    self.width = Screen:getWidth()
    self.height = Screen:getHeight()
    self:rebuildUI()
    UIManager:setDirty(self, "full")
    UIManager:forceRePaint()
    return false
end

function DashboardWidget:onResume()
    self.is_locked = false
    self.width = Screen:getWidth()
    self.height = Screen:getHeight()
    self:rebuildUI()
    UIManager:setDirty(self, "full")
    self:scheduleHourlyNowMarker()

    local today_str = os.date("%Y-%m-%d")
    local synced_ms = (type(self.data) == "table" and tonumber(self.data.syncedAtMs)) or 0
    local age_sec = os.time() - math.floor(synced_ms / 1000)
    if (self._last_sync_ymd and self._last_sync_ymd ~= today_str) or age_sec > 1800 or age_sec < 0 then
        UIManager:scheduleIn(0.8, function()
            if UIManager:isWidgetShown(self) and not self.is_locked and not self.is_closing then
                self:triggerManualRefresh()
            end
        end)
    end
    return false
end

function DashboardWidget:onCloseWidget()
    self:unscheduleHourlyNowMarker()
    if G_reader_settings then
        G_reader_settings:saveSetting("screensaver_type", self._prev_ss_type)
        G_reader_settings:saveSetting("screensaver_show_message", self._prev_ss_msg)
    end
    if self._orig_rotation ~= nil and Screen:getRotationMode() ~= self._orig_rotation then
        pcall(function()
            Screen:setRotationMode(self._orig_rotation)
            if not self.exit_on_close and UIManager.onRotation then
                UIManager:onRotation()
            end
        end)
    end
end

function DashboardWidget:onClose()
    if self.is_closing then return true end
    self.is_closing = true
    self:rebuildUI()
    UIManager:setDirty(self, "ui", self._top_region)
    UIManager:forceRePaint()

    UIManager:scheduleIn(0.05, function()
        -- Exit straight back to Kindle Home Screen (skip returning to KOReader FileManager)
        UIManager:close(self)
        if self.onExitApp then
            self.onExitApp()
        else
            UIManager:quit()
        end
    end)
    return true
end

function DashboardWidget:openEventDetail(ev)
    UIManager:show(EventDetailModal:new{ event = ev })
end

function DashboardWidget:getUrgentTodayTasks()
    local res = {}
    local tasks = (type(self.data) == "table" and type(self.data.tasks) == "table") and self.data.tasks or {}
    local today_str = os.date("%Y-%m-%d")
    for _, t in ipairs(tasks) do
        if type(t) == "table" and tonumber(t.quadrant) == 1 then
            local d = type(t.dueDate) == "string" and t.dueDate:sub(1, 10) or ""
            if d ~= "" and d <= today_str then
                table.insert(res, t)
            end
        end
    end
    return res
end

function DashboardWidget:tasksByQuadrant()
    if self._qmap then
        return self._qmap
    end
    local qmap = { [1] = {}, [2] = {}, [3] = {}, [4] = {} }
    local tasks = (type(self.data) == "table" and type(self.data.tasks) == "table") and self.data.tasks or {}
    local f = self.task_filters or { today = true }
    local today_str = os.date("%Y-%m-%d")
    local tom_str = shiftDate(today_str, 1)
    local plus7_str = shiftDate(today_str, 7)

    for _, t in ipairs(tasks) do
        if type(t) == "table" and type(t.id) == "string" then
            local d = type(t.dueDate) == "string" and t.dueDate:sub(1, 10) or ""
            local matched = false
            if f.all then
                matched = true
            else
                if f.today and d ~= "" and d <= today_str then
                    matched = true
                elseif f.tomorrow and d == tom_str then
                    matched = true
                elseif f.week7 and d > today_str and d <= plus7_str then
                    matched = true
                end
            end
            if matched then
                local q = tonumber(t.quadrant) or 4
                if q < 1 or q > 4 then q = 4 end
                table.insert(qmap[q], t)
            end
        end
    end
    self._qmap = qmap
    return qmap
end

function DashboardWidget:toggleTaskFilter(key)
    local f = self.task_filters
    if key == "all" then
        if f.all then
            f.all = false
            f.today = true
            f.tomorrow = false
            f.week7 = false
        else
            f.all = true
            f.today = false
            f.tomorrow = false
            f.week7 = false
        end
    else
        f.all = false
        f[key] = not f[key]
        if not (f.today or f.tomorrow or f.week7 or f.all) then
            f.today = true
        end
    end
    self._qmap = nil

    local needs_all = (f.tomorrow or f.week7 or f.all)
    local cur_scope = (type(self.data) == "table" and self.data.taskScope) or "today"
    if needs_all and cur_scope ~= "all" and self.onFetchAllTasks and not self.is_loading_tasks then
        self.is_loading_tasks = true
        self:rebuildUI()
        UIManager:setDirty(self, "ui", self._top_region)
        UIManager:forceRePaint()

        UIManager:scheduleIn(0.05, function()
            self.onFetchAllTasks(function(res, err)
                self.is_loading_tasks = false
                if res and type(res.tasks) == "table" then
                    if type(self.data) ~= "table" then
                        self.data = {}
                    end
                    self.data.tasks = res.tasks
                    self.data.taskScope = "all"
                    self.data.ticktickConnected = (res.ticktickConnected ~= false)
                    self._qmap = nil
                    self.last_error = nil
                    if self.onSaveCache then
                        pcall(self.onSaveCache, self.data)
                    end
                elseif err then
                    self.last_error = err
                end
                self:rebuildUI()
                UIManager:setDirty(self, "flashui")
            end)
        end)
        return
    end

    self:rebuildUI()
    UIManager:setDirty(self, "ui")
end

function DashboardWidget:completeTask(task, on_finish)
    if not self.onCompleteTask or type(task) ~= "table" then
        if on_finish then on_finish(false, "Unavailable") end
        return
    end
    self.onCompleteTask(task.projectId, task.id, function(res, err)
        if res and res.ok then
            if type(self.data) == "table" and type(self.data.tasks) == "table" then
                local next_tasks = {}
                for _, item in ipairs(self.data.tasks) do
                    if not (type(item) == "table" and item.id == task.id) then
                        table.insert(next_tasks, item)
                    end
                end
                self.data.tasks = next_tasks
                self._qmap = nil
                if self.onSaveCache then
                    pcall(self.onSaveCache, self.data)
                end
            end
            self:rebuildUI()
            UIManager:setDirty(self, "flashui")
            if on_finish then on_finish(true, nil) end
        else
            if on_finish then on_finish(false, err or "Sync error") end
        end
    end)
end

function DashboardWidget:openTaskDetail(task)
    UIManager:show(TaskDetailModal:new{
        task = task,
        onComplete = function(t, cb)
            self:completeTask(t, cb)
        end,
    })
end

function DashboardWidget:openQuadrantList(q_idx)
    UIManager:show(QuadrantListModal:new{
        quadrant = q_idx,
        getTasks = function(idx)
            local qmap = self:tasksByQuadrant()
            return qmap[idx] or {}
        end,
        onSelectTask = function(task)
            self:openTaskDetail(task)
        end,
    })
end

function DashboardWidget:getHabitStats()
    local raw = (type(self.data) == "table" and type(self.data.habits) == "table") and self.data.habits or {}
    local due_done, due_total = 0, 0
    local all_done, all_total = 0, 0
    for _, h in ipairs(raw) do
        if type(h) == "table" then
            all_total = all_total + 1
            if h.completedToday then all_done = all_done + 1 end
            if h.dueToday ~= false then
                due_total = due_total + 1
                if h.completedToday then due_done = due_done + 1 end
            end
        end
    end
    if due_total == 0 and all_total > 0 then
        return all_done, all_total, all_total
    end
    return due_done, due_total, all_total
end

function DashboardWidget:getFilteredHabits()
    local raw = (type(self.data) == "table" and type(self.data.habits) == "table") and self.data.habits or {}
    if self.habit_filter == "all" then
        return raw
    end
    local out = {}
    for _, h in ipairs(raw) do
        if type(h) == "table" and h.dueToday ~= false then
            table.insert(out, h)
        end
    end
    return out
end

function DashboardWidget:checkinHabit(habit, opts, on_finish)
    if not self.onCheckinHabit or type(habit) ~= "table" then
        self.saving_habit_id = nil
        if on_finish then on_finish(false, "Unavailable") end
        return
    end
    self.onCheckinHabit(habit.id, opts, function(res, err)
        self.saving_habit_id = nil
        if res and res.ok then
            if type(self.data) == "table" then
                if type(res.habits) == "table" then
                    self.data.habits = res.habits
                elseif type(self.data.habits) == "table" then
                    for _, item in ipairs(self.data.habits) do
                        if type(item) == "table" and item.id == habit.id then
                            local val = tonumber(opts.value) or 0
                            local goal = tonumber(item.goal) or 1
                            local st = tonumber(opts.status) or 0
                            local done = (st == 2) or (item.type == "Real" and goal > 0 and val >= goal)
                            local was_done = (item.completedToday == true)
                            item.todayValue = val
                            item.todayStatus = st
                            item.completedToday = done
                            local wd_arr = item.weekDays or item.last7
                            if type(wd_arr) == "table" then
                                local idx_1 = (type(item.todayWeekdayIdx) == "number") and (item.todayWeekdayIdx + 1) or #wd_arr
                                if idx_1 >= 1 and idx_1 <= #wd_arr then
                                    wd_arr[idx_1] = done
                                end
                            end
                            if type(res.result) == "table" and type(res.result.checkins) == "table" and res.result.checkins[1] and res.result.checkins[1].id then
                                item.checkinId = tostring(res.result.checkins[1].id)
                            end
                            if done and not was_done then
                                item.totalCheckIns = (tonumber(item.totalCheckIns) or 0) + 1
                            elseif (not done) and was_done then
                                item.totalCheckIns = math.max(0, (tonumber(item.totalCheckIns) or 0) - 1)
                            end
                            break
                        end
                    end
                end
                if self.onSaveCache then
                    pcall(self.onSaveCache, self.data)
                end
            end
            self:rebuildUI()
            UIManager:setDirty(self, "flashui")
            if on_finish then on_finish(true, nil) end
        else
            if on_finish then on_finish(false, err or "Sync error") end
        end
    end)
end

function DashboardWidget:triggerQuickHabitCheckin(habit, opts)
    if self.saving_habit_id or not habit then return end
    self.saving_habit_id = habit.id
    self.last_error = nil
    self:rebuildUI()
    UIManager:setDirty(self, "ui", self._body_region)
    UIManager:forceRePaint()

    UIManager:scheduleIn(0.05, function()
        self:checkinHabit(habit, opts, function(ok, err)
            self.saving_habit_id = nil
            if not ok then
                self.last_error = err or "Habit update failed"
                self:rebuildUI()
                UIManager:setDirty(self, "ui")
            end
        end)
    end)
end

function DashboardWidget:openHabitDetail(habit)
    UIManager:show(HabitDetailModal:new{
        habit = habit,
        onCheckin = function(h, opts, cb)
            self:checkinHabit(h, opts, cb)
        end,
    })
end

function DashboardWidget:triggerManualRefresh()
    if self.is_syncing then return end
    self.is_syncing = true
    self:rebuildUI()
    UIManager:setDirty(self, "ui", self._top_region)
    UIManager:forceRePaint()

    local f = self.task_filters or {}
    local task_scope = (f.tomorrow or f.week7 or f.all) and "all" or "today"

    UIManager:scheduleIn(0.05, function()
        self.onRefresh(function(data, err)
            self.is_syncing = false
            if data then
                self.data = data
                self._by_date = nil
                self._qmap = nil
                self._last_sync_ymd = os.date("%Y-%m-%d")
                self.last_error = nil
            else
                self.last_error = err or "Sync failed"
            end
            self:rebuildUI()
            UIManager:setDirty(self, "flashui")
        end, task_scope)
    end)
end

function DashboardWidget:updateData(data, err)
    self.data = data or self.data
    self._by_date = nil
    self._qmap = nil
    if data then
        self._last_sync_ymd = os.date("%Y-%m-%d")
    end
    self.last_error = err
    self:rebuildUI()
    UIManager:setDirty(self, "flashui")
end

function DashboardWidget:eventsByDateMap()
    if self._by_date then
        return self._by_date
    end
    local map = {}
    local events = (type(self.data) == "table" and type(self.data.events) == "table") and self.data.events or {}
    for _, ev in ipairs(events) do
        local d = type(ev) == "table" and type(ev.date) == "string" and ev.date or nil
        if d then
            if not map[d] then map[d] = {} end
            table.insert(map[d], ev)
        end
    end
    self._by_date = map
    return map
end

function DashboardWidget:getWeatherLine()
    local d = type(self.data) == "table" and self.data or {}
    local w = type(d.weather) == "table" and d.weather or nil
    local sync_str = (type(d.syncedAtLabel) == "string" and d.syncedAtLabel ~= "")
        and ("Synced " .. d.syncedAtLabel)
        or "Not synced"
    local err_suffix = self.last_error and ("  |  " .. tostring(self.last_error)) or ""

    if w and type(w.tempC) == "number" then
        local city = type(w.city) == "string" and w.city ~= "" and w.city or "Weather"
        local cond = type(w.condition) == "string" and w.condition or ""
        local min_c = type(w.minC) == "number" and w.minC or w.tempC
        local max_c = type(w.maxC) == "number" and w.maxC or w.tempC
        return string.format("%s %.0f°C %s (%.0f°/%.0f°)  |  %s%s", city, w.tempC, cond, min_c, max_c, sync_str, err_suffix)
    end
    return "Weather unavailable  |  " .. sync_str .. err_suffix
end

function DashboardWidget:navigateDate(delta)
    if self.active_tab == "today" or self.active_tab == "tomorrow" then
        self.selected_date = shiftDate(self.selected_date, delta)
    elseif self.active_tab == "week" then
        self.selected_date = shiftDate(self.selected_date, delta * 7)
    else
        self.view_year, self.view_month = shiftMonth(self.view_year, self.view_month, delta)
    end
    self:rebuildUI()
    UIManager:setDirty(self, "ui")
end

-- Instant tap pill moved above EventDetailModal/QuadrantListModal
function DashboardWidget:buildTopBar(pad)
    local inner_w = self.width - pad * 2
    local title_str
    if self.active_tab == "week" and not self.is_locked then
        local mon = getMondayOfWeek(self.selected_date)
        title_str = formatHumanDate(mon, "Week %W") .. "  -  " .. formatHumanDate(mon, "%b %Y")
    elseif self.active_tab == "month" and not self.is_locked then
        local ts = os.time({ year = self.view_year, month = self.view_month, day = 1, hour = 12 })
        title_str = os.date("%B %Y", ts)
    else
        local d = (self.is_locked or self.active_tab == "tasks" or self.active_tab == "habits") and os.date("%Y-%m-%d") or self.selected_date
        title_str = formatHumanDate(d, "%A, %d %b")
    end

    local sub_str = self:getWeatherLine()

    if self.is_locked then
        local bat = getBatteryText()
        local badge = FrameContainer:new{
            bordersize = Size.border.thin,
            radius = Size.radius.button,
            background = Blitbuffer.COLOR_GRAY_E,
            padding_left = 8,
            padding_right = 10,
            padding_top = 4,
            padding_bottom = 4,
            HorizontalGroup:new{
                align = "center",
                ImageWidget:new{
                    file = ICON_DIR .. "lock.png",
                    width = 16,
                    height = 16,
                    alpha = true,
                },
                HorizontalSpan:new{ width = 6 },
                TextWidget:new{
                    text = bat ~= "" and bat or "LOCKED",
                    face = Font:getFace("smallinfofont", 14),
                    bold = true,
                },
            },
        }
        local left_col = VerticalGroup:new{
            align = "left",
            TextWidget:new{
                text = title_str,
                face = Font:getFace("cfont", 19),
                bold = true,
                max_width = inner_w - badge:getSize().w - 10,
            },
            TextBoxWidget:new{
                text = sub_str,
                face = Font:getFace("smallinfofont", 13),
                width = inner_w - badge:getSize().w - 10,
            },
        }
        local gap = math.max(4, inner_w - left_col:getSize().w - badge:getSize().w)
        return VerticalGroup:new{
            align = "left",
            HorizontalGroup:new{
                align = "center",
                left_col,
                HorizontalSpan:new{ width = gap },
                badge,
            },
            vspace(5),
            LineWidget:new{
                dimen = Geom:new{ w = inner_w, h = Size.line.medium },
                background = Blitbuffer.COLOR_BLACK,
            },
        }
    end

    local bat = getBatteryText()
    local panel_btn = makeChipButton("Panel", 11, 7, 14, false, true, function()
        self:openQuickPanel()
    end)
    panel_btn.revert_flash = true
    local rot_btn = makeChipButton(self:isLandscape() and "Port" or "Land", 12, 7, 14, false, true, function()
        self:toggleRotation()
    end)
    local refresh_btn = makeChipButton(
        self.is_syncing and "Syncing..." or "Refresh",
        12, 7, 14,
        self.is_syncing, not self.is_syncing,
        function() self:triggerManualRefresh() end,
        self.is_syncing,
        self.is_syncing and "refresh_inv.png" or "refresh.png"
    )
    local close_btn = makeChipButton(
        self.is_closing and "Closing..." or "X",
        self.is_closing and 12 or 20,
        7,
        14,
        true,
        not self.is_closing,
        function() self:onClose() end,
        self.is_closing
    )
    local right_grp = HorizontalGroup:new{
        align = "center",
        TextWidget:new{
            text = bat,
            face = Font:getFace("smallinfofont", 13),
        },
        HorizontalSpan:new{ width = 6 },
        panel_btn,
        HorizontalSpan:new{ width = 5 },
        rot_btn,
        HorizontalSpan:new{ width = 5 },
        refresh_btn,
        HorizontalSpan:new{ width = 5 },
        close_btn,
    }

    local left_w = math.max(120, inner_w - right_grp:getSize().w - 8)
    local left_col = VerticalGroup:new{
        align = "left",
        TextWidget:new{
            text = title_str,
            face = Font:getFace("cfont", 18),
            bold = true,
            max_width = left_w,
        },
        TextBoxWidget:new{
            text = sub_str,
            face = Font:getFace("smallinfofont", 12),
            width = left_w,
        },
    }
    local gap = math.max(4, inner_w - left_col:getSize().w - right_grp:getSize().w)

    local subnav
    if self.active_tab == "tasks" then
        local qmap = self:tasksByQuadrant()
        local total_tasks = #qmap[1] + #qmap[2] + #qmap[3] + #qmap[4]
        local f = self.task_filters or { today = true }
        local filter_chips = {
            { key = "today", label = "Today" },
            { key = "tomorrow", label = "Tomorrow" },
            { key = "week7", label = "7 Days" },
            { key = "all", label = "All" },
        }
        local chips_row = { align = "center" }
        for idx, fc in ipairs(filter_chips) do
            local active = (f[fc.key] == true)
            table.insert(chips_row, makeChipButton(fc.label, 12, 6, 13, active, not self.is_loading_tasks, function()
                self:toggleTaskFilter(fc.key)
            end, active))
            if idx < #filter_chips then
                table.insert(chips_row, HorizontalSpan:new{ width = 6 })
            end
        end
        local left_chips = HorizontalGroup:new(chips_row)
        local right_lbl = self.is_loading_tasks and "Loading..." or string.format("%d shown", total_tasks)
        local right_stat = TextWidget:new{
            text = right_lbl,
            face = Font:getFace("smallinfofont", 12),
            bold = true,
        }
        local stat_gap = math.max(8, inner_w - left_chips:getSize().w - right_stat:getSize().w)

        subnav = FrameContainer:new{
            width = self.width,
            bordersize = 0,
            background = Blitbuffer.COLOR_GRAY_E,
            padding_left = pad,
            padding_right = pad,
            padding_top = 4,
            padding_bottom = 4,
            HorizontalGroup:new{
                align = "center",
                left_chips,
                HorizontalSpan:new{ width = stat_gap },
                right_stat,
            },
        }
    elseif self.active_tab == "habits" then
        local h_done, h_due, h_total = self:getHabitStats()
        local all_done = (h_due > 0 and h_done >= h_due)
        local f_today = makeChipButton(
            string.format("Today (%d)", h_due),
            12, 6, 13, self.habit_filter == "today", true,
            (self.habit_filter ~= "today") and function()
                self.habit_filter = "today"
                self.habit_page = 1
                self:rebuildUI()
                UIManager:setDirty(self, "ui")
            end or nil,
            self.habit_filter == "today"
        )
        local f_all = makeChipButton(
            string.format("All (%d)", h_total),
            12, 6, 13, self.habit_filter == "all", true,
            (self.habit_filter ~= "all") and function()
                self.habit_filter = "all"
                self.habit_page = 1
                self:rebuildUI()
                UIManager:setDirty(self, "ui")
            end or nil,
            self.habit_filter == "all"
        )
        local left_chips = HorizontalGroup:new{
            align = "center",
            f_today,
            HorizontalSpan:new{ width = 6 },
            f_all,
        }
        local stat_txt = all_done and string.format("%d/%d ALL DONE!", h_done, h_due) or string.format("%d/%d Done", h_done, h_due)
        local right_pill = FrameContainer:new{
            bordersize = Size.border.thin,
            radius = 4,
            background = all_done and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
            padding_left = 8,
            padding_right = 8,
            padding_top = 3,
            padding_bottom = 3,
            TextWidget:new{
                text = stat_txt,
                face = Font:getFace("smallinfofont", 12),
                bold = true,
                fgcolor = all_done and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK,
                bgcolor = all_done and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
            },
        }
        local stat_gap = math.max(8, inner_w - left_chips:getSize().w - right_pill:getSize().w)

        subnav = FrameContainer:new{
            width = self.width,
            bordersize = 0,
            background = Blitbuffer.COLOR_GRAY_E,
            padding_left = pad,
            padding_right = pad,
            padding_top = 4,
            padding_bottom = 4,
            HorizontalGroup:new{
                align = "center",
                left_chips,
                HorizontalSpan:new{ width = stat_gap },
                right_pill,
            },
        }
    else
        local nav_label
        if self.active_tab == "today" or self.active_tab == "tomorrow" then
            local today_str = os.date("%Y-%m-%d")
            local tom_str = shiftDate(today_str, 1)
            local prefix = ""
            if self.selected_date == today_str then
                prefix = "Today  |  "
            elseif self.selected_date == tom_str then
                prefix = "Tomorrow  |  "
            end
            nav_label = prefix .. formatHumanDate(self.selected_date, "%d %b %Y")
        elseif self.active_tab == "week" then
            local mon = getMondayOfWeek(self.selected_date)
            local sun = shiftDate(mon, 6)
            nav_label = formatHumanDate(mon, "%d %b") .. " - " .. formatHumanDate(sun, "%d %b %Y")
        else
            local ts = os.time({ year = self.view_year, month = self.view_month, day = 1, hour = 12 })
            nav_label = os.date("%B %Y", ts)
        end

        local prev_btn = makeChipButton("< Prev", 12, 6, 13, false, true, function()
            self:navigateDate(-1)
        end)
        local next_btn = makeChipButton("Next >", 12, 6, 13, false, true, function()
            self:navigateDate(1)
        end)
        local mid_lbl = TouchBox:new{
            callback = function()
                self.selected_date = os.date("%Y-%m-%d")
                self.view_year = tonumber(os.date("%Y"))
                self.view_month = tonumber(os.date("%m"))
                if self.active_tab == "tomorrow" then
                    self.active_tab = "today"
                end
                self:rebuildUI()
                UIManager:setDirty(self, "ui")
            end,
            TextWidget:new{
                text = nav_label,
                face = Font:getFace("cfont", 14),
                bold = true,
            },
        }
        local nav_gap_l = math.max(4, math.floor((inner_w - prev_btn:getSize().w - next_btn:getSize().w - mid_lbl:getSize().w) / 2))
        local nav_gap_r = math.max(4, inner_w - prev_btn:getSize().w - next_btn:getSize().w - mid_lbl:getSize().w - nav_gap_l)

        subnav = FrameContainer:new{
            width = self.width,
            bordersize = 0,
            background = Blitbuffer.COLOR_GRAY_E,
            padding_left = pad,
            padding_right = pad,
            padding_top = 4,
            padding_bottom = 4,
            HorizontalGroup:new{
                align = "center",
                prev_btn,
                HorizontalSpan:new{ width = nav_gap_l },
                mid_lbl,
                HorizontalSpan:new{ width = nav_gap_r },
                next_btn,
            },
        }
    end

    return VerticalGroup:new{
        align = "left",
        FrameContainer:new{
            width = self.width,
            bordersize = 0,
            background = Blitbuffer.COLOR_WHITE,
            padding_left = pad,
            padding_right = pad,
            padding_top = 6,
            padding_bottom = 4,
            HorizontalGroup:new{
                align = "center",
                left_col,
                HorizontalSpan:new{ width = gap },
                right_grp,
            },
        },
        LineWidget:new{
            dimen = Geom:new{ w = self.width, h = Size.line.thin },
            background = Blitbuffer.COLOR_GRAY,
        },
        subnav,
        LineWidget:new{
            dimen = Geom:new{ w = self.width, h = Size.line.medium },
            background = Blitbuffer.COLOR_BLACK,
        },
    }
end

local function layoutOverlaps(timed_list)
    table.sort(timed_list, function(a, b)
        if a.s_min ~= b.s_min then return a.s_min < b.s_min end
        return a.e_min < b.e_min
    end)

    local placed = {}
    local active = {}
    local current_group = {}
    local group_end = -1

    local function flushGroup(group)
        local max_c = 1
        for _, item in ipairs(group) do
            if item.col + 1 > max_c then max_c = item.col + 1 end
        end
        for _, item in ipairs(group) do
            item.cols = max_c
        end
    end

    for _, ev in ipairs(timed_list) do
        if ev.s_min >= group_end and #current_group > 0 then
            flushGroup(current_group)
            current_group = {}
            active = {}
        end

        local used = {}
        local next_active = {}
        for _, act in ipairs(active) do
            if act.e_min > ev.s_min then
                used[act.col] = true
                table.insert(next_active, act)
            end
        end
        active = next_active

        local col = 0
        while used[col] do col = col + 1 end

        local item = { ev = ev.raw, s_min = ev.s_min, e_min = ev.e_min, col = col, cols = 1 }
        table.insert(active, item)
        table.insert(current_group, item)
        table.insert(placed, item)
        if ev.e_min > group_end then group_end = ev.e_min end
    end

    if #current_group > 0 then
        flushGroup(current_group)
    end
    return placed
end

function DashboardWidget:buildTimelineColumn(col_w, start_hr, end_hr, px_per_hr, timed_events, canvas_h, now_min)
    local time_face = Font:getFace("smallinfofont", 11)
    local axis_probe = TextWidget:new{ text = "23:00", face = time_face, bold = true }
    local probe_sz = axis_probe:getSize()
    local axis_w = probe_sz.w + 8
    local timeline_x = axis_w + 8
    local tick_y_off = math.floor(probe_sz.h / 2)
    local timeline_w = math.max(60, col_w - timeline_x)
    local total_hrs = end_hr - start_hr
    local actual_grid_h = px_per_hr * total_hrs

    local canvas_items = {
        dimen = Geom:new{ w = col_w, h = canvas_h },
    }

    table.insert(canvas_items, LineWidget:new{
        dimen = Geom:new{ w = Size.line.thin, h = actual_grid_h },
        background = Blitbuffer.COLOR_GRAY,
        overlap_offset = { axis_w, tick_y_off },
    })

    for h = start_hr, end_hr do
        local y = (h - start_hr) * px_per_hr
        local lbl = TextWidget:new{
            text = string.format("%02d:00", h),
            face = time_face,
            bold = true,
            overlap_offset = { 0, y },
        }
        table.insert(canvas_items, lbl)
        table.insert(canvas_items, LineWidget:new{
            dimen = Geom:new{ w = timeline_w, h = Size.line.thin },
            background = Blitbuffer.COLOR_GRAY_E,
            overlap_offset = { timeline_x, y + tick_y_off },
        })
    end

    local win_start_min = start_hr * 60
    local win_end_min = end_hr * 60
    -- Hourly current-hour indicator line (Today + Unlocked only; never on screensaver)
    if type(now_min) == "number" and now_min >= win_start_min and now_min < win_end_min then
        local now_y = math.floor(((now_min - win_start_min) / 60) * px_per_hr) + tick_y_off
        table.insert(canvas_items, LineWidget:new{
            dimen = Geom:new{ w = 7, h = 7 },
            background = Blitbuffer.COLOR_BLACK,
            overlap_offset = { axis_w - 3, now_y - 3 },
        })
        table.insert(canvas_items, LineWidget:new{
            dimen = Geom:new{ w = col_w - axis_w, h = Size.line.medium },
            background = Blitbuffer.COLOR_BLACK,
            overlap_offset = { axis_w, now_y - 1 },
        })
    end
    local min_visual_mins = math.max(15, math.ceil((24 / math.max(1, px_per_hr)) * 60))
    local clipped = {}
    for _, ev in ipairs(timed_events) do
        if ev.e_min > win_start_min and ev.s_min < win_end_min then
            local cs = math.max(ev.s_min, win_start_min)
            local ce = math.min(ev.e_min, win_end_min)
            table.insert(clipped, {
                raw = ev.raw,
                real_s = cs,
                real_e = ce,
                s_min = cs,
                e_min = math.min(win_end_min, math.max(ce, cs + min_visual_mins)),
            })
        end
    end

    local laid_out = layoutOverlaps(clipped)
    local real_by_ev = {}
    for _, c in ipairs(clipped) do
        real_by_ev[c.raw] = c
    end

    for _, item in ipairs(laid_out) do
        local orig = real_by_ev[item.ev] or item
        local y0 = math.floor(((orig.s_min - win_start_min) / 60) * px_per_hr) + tick_y_off + 1
        local y1 = math.floor(((orig.real_e - win_start_min) / 60) * px_per_hr) + tick_y_off - 1
        local box_h = math.max(24, y1 - y0)
        local col_gap = 4
        local sub_w = math.floor((timeline_w - (item.cols - 1) * col_gap) / item.cols)
        local x0 = timeline_x + item.col * (sub_w + col_gap)

        local ev = item.ev
        local icon_file = sourceMeta(ev.source)
        local is_work = (ev.source == "WORK")
        local is_now_ev = (type(now_min) == "number") and (orig.s_min < (now_min + 60)) and (orig.real_e > now_min)
        local card_bg = is_now_ev and Blitbuffer.COLOR_BLACK or (is_work and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE)
        local card_fg = is_now_ev and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
        local bdr = (is_work or is_now_ev) and Size.border.default or Size.border.thin
        local time_lbl = (ev.startTime or "") .. "-" .. (ev.endTime or "")
        local pad_l, pad_r = 5, 4
        local inner_card_w = math.max(30, sub_w - bdr * 2 - pad_l - pad_r)

        local right_badge = is_now_ev and FrameContainer:new{
            bordersize = 0,
            radius = 3,
            background = Blitbuffer.COLOR_WHITE,
            padding_left = 5,
            padding_right = 5,
            padding_top = 1,
            padding_bottom = 1,
            TextWidget:new{
                text = "NOW",
                face = Font:getFace("smallinfofont", 10),
                bold = true,
                fgcolor = Blitbuffer.COLOR_BLACK,
                bgcolor = Blitbuffer.COLOR_WHITE,
            },
        } or ImageWidget:new{
            file = ICON_DIR .. icon_file,
            width = 12,
            height = 12,
            alpha = true,
        }
        local right_w = right_badge:getSize().w
        local text_w = math.max(24, inner_card_w - right_w - 5)

        local two_line_inner = VerticalGroup:new{
            align = "left",
            TextWidget:new{
                text = ev.title or "(No title)",
                face = Font:getFace("cfont", 13),
                bold = true,
                fgcolor = card_fg,
                bgcolor = card_bg,
                max_width = text_w,
            },
            TextWidget:new{
                text = time_lbl,
                face = Font:getFace("smallinfofont", 11),
                fgcolor = card_fg,
                bgcolor = card_bg,
                max_width = text_w,
            },
        }
        local use_two_line = (box_h >= two_line_inner:getSize().h + bdr * 2 + 6)
        local card_inner = use_two_line and two_line_inner or TextWidget:new{
            text = (ev.startTime or "") .. " " .. (ev.title or ""),
            face = Font:getFace("cfont", 12),
            bold = true,
            fgcolor = card_fg,
            bgcolor = card_bg,
            max_width = text_w,
        }

        local row_group = HorizontalGroup:new{
            align = "center",
            card_inner,
            HorizontalSpan:new{ width = math.max(2, inner_card_w - card_inner:getSize().w - right_w) },
            right_badge,
        }

        table.insert(canvas_items, TouchBox:new{
            overlap_offset = { x0, y0 },
            revert_flash = true,
            callback = (not self.is_locked) and function()
                self:openEventDetail(ev)
            end or nil,
            FrameContainer:new{
                width = sub_w,
                height = box_h,
                bordersize = bdr,
                radius = 5,
                background = card_bg,
                padding_left = pad_l,
                padding_right = pad_r,
                padding_top = use_two_line and 3 or 2,
                padding_bottom = 2,
                LeftContainer:new{
                    dimen = Geom:new{ w = inner_card_w, h = math.max(14, box_h - bdr * 2 - (use_two_line and 5 or 4)) },
                    row_group,
                },
            },
        })
    end

    return OverlapGroup:new(canvas_items)
end

-- 2-Column Day Timeline (06:00-15:00 Left | 15:00-23:00 Right)
function DashboardWidget:buildDayTimeline(pad, avail_h)
    local inner_w = self.width - pad * 2
    local target_date = self.is_locked and os.date("%Y-%m-%d") or self.selected_date
    local all_day_events = {}
    local timed_events = {}

    local by_date = self:eventsByDateMap()
    for _, ev in ipairs(by_date[target_date] or {}) do
        if ev.allDay then
            table.insert(all_day_events, ev)
        else
            local sm = hhmmToMinutes(ev.startTime)
            local em = hhmmToMinutes(ev.endTime)
            if sm then
                if not em or em <= sm then em = sm + 30 end
                table.insert(timed_events, { raw = ev, s_min = sm, e_min = em })
            end
        end
    end

    local all_day_h = 0
    local stack_children = { align = "left" }

    if #all_day_events > 0 then
        local first = all_day_events[1]
        local icon_file = sourceMeta(first.source)
        local extra = #all_day_events > 1 and string.format(" (+%d)", #all_day_events - 1) or ""
        local pill_inner = HorizontalGroup:new{
            align = "center",
            ImageWidget:new{
                file = ICON_DIR .. icon_file,
                width = 13,
                height = 13,
                alpha = true,
            },
            HorizontalSpan:new{ width = 6 },
            TextWidget:new{
                text = "ALL DAY: " .. (first.title or "") .. extra,
                face = Font:getFace("smallinfofont", 12),
                bold = true,
                max_width = inner_w - 40,
            },
        }
        local pill_sz = pill_inner:getSize()
        local pill = TouchBox:new{
            revert_flash = true,
            callback = (not self.is_locked) and function()
                self:openEventDetail(first)
            end or nil,
            FrameContainer:new{
                width = inner_w,
                bordersize = Size.border.thin,
                radius = 5,
                background = Blitbuffer.COLOR_GRAY_E,
                padding_left = 8,
                padding_right = 8,
                padding_top = 3,
                padding_bottom = 3,
                LeftContainer:new{
                    dimen = Geom:new{ w = inner_w - 18, h = pill_sz.h },
                    pill_inner,
                },
            },
        }
        all_day_h = pill:getSize().h + 5
        table.insert(stack_children, pill)
        table.insert(stack_children, vspace(5))
    end

    if self.is_locked then
        local d_tbl = type(self.data) == "table" and self.data or {}
        if d_tbl.ticktickConnected == true then
            local urgent = self:getUrgentTodayTasks()
            local h_done, h_due = self:getHabitStats()
            local all_habits_done = (h_due > 0 and h_done >= h_due)
            local today_str = os.date("%Y-%m-%d")
            local tom_str = shiftDate(today_str, 1)
            local hdr_badge = FrameContainer:new{
                bordersize = 0,
                radius = 4,
                background = Blitbuffer.COLOR_BLACK,
                padding_left = 7,
                padding_right = 7,
                padding_top = 2,
                padding_bottom = 2,
                TextWidget:new{
                    text = string.format("URGENT & IMPORTANT (%d)", #urgent),
                    face = Font:getFace("smallinfofont", 11),
                    bold = true,
                    fgcolor = Blitbuffer.COLOR_WHITE,
                    bgcolor = Blitbuffer.COLOR_BLACK,
                },
            }

            local card_inner_w = inner_w - 18
            local hdr_bar = hdr_badge
            if h_due > 0 then
                local hab_bg = all_habits_done and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_E
                local hab_fg = all_habits_done and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
                local hab_txt = all_habits_done
                    and string.format("HABITS: %d/%d ALL DONE", h_done, h_due)
                    or string.format("HABITS: %d/%d", h_done, h_due)
                local hab_badge = FrameContainer:new{
                    bordersize = all_habits_done and 0 or Size.border.thin,
                    radius = 4,
                    background = hab_bg,
                    padding_left = 7,
                    padding_right = 7,
                    padding_top = all_habits_done and 2 or 1,
                    padding_bottom = all_habits_done and 2 or 1,
                    TextWidget:new{
                        text = hab_txt,
                        face = Font:getFace("smallinfofont", 11),
                        bold = true,
                        fgcolor = hab_fg,
                        bgcolor = hab_bg,
                    },
                }
                local h_gap = math.max(6, card_inner_w - hdr_badge:getSize().w - hab_badge:getSize().w)
                hdr_bar = HorizontalGroup:new{
                    align = "center",
                    hdr_badge,
                    HorizontalSpan:new{ width = h_gap },
                    hab_badge,
                }
            end

            local box_items = {
                align = "left",
                hdr_bar,
            }
            if #urgent == 0 then
                table.insert(box_items, vspace(3))
                table.insert(box_items, TextWidget:new{
                    text = "No urgent & important tasks due today.",
                    face = Font:getFace("smallinfofont", 12),
                    fgcolor = Blitbuffer.COLOR_GRAY_3,
                    max_width = card_inner_w,
                })
            else
                local max_show = 3
                for idx = 1, math.min(max_show, #urgent) do
                    local t = urgent[idx]
                    local badge = formatDueBadge(t, today_str, tom_str)
                    local suffix = badge and (" (" .. badge .. ")") or ""
                    table.insert(box_items, vspace(3))
                    table.insert(box_items, TextWidget:new{
                        text = "• " .. (t.title or "(Untitled)") .. suffix,
                        face = Font:getFace("cfont", 12),
                        bold = true,
                        max_width = card_inner_w,
                    })
                end
                if #urgent > max_show then
                    table.insert(box_items, vspace(2))
                    table.insert(box_items, TextWidget:new{
                        text = string.format("+%d more urgent & important task(s)", #urgent - max_show),
                        face = Font:getFace("smallinfofont", 11),
                    })
                end
            end

            local task_stack = VerticalGroup:new(box_items)
            local task_box = FrameContainer:new{
                width = inner_w,
                bordersize = Size.border.default,
                radius = 5,
                background = Blitbuffer.COLOR_WHITE,
                padding_left = 8,
                padding_right = 8,
                padding_top = 5,
                padding_bottom = 5,
                LeftContainer:new{
                    dimen = Geom:new{ w = card_inner_w, h = task_stack:getSize().h },
                    task_stack,
                },
            }
            all_day_h = all_day_h + task_box:getSize().h + 6
            table.insert(stack_children, task_box)
            table.insert(stack_children, vspace(6))
        end
    end

    local grid_h = math.max(180, avail_h - all_day_h - 22)
    local px_per_hr = math.floor(grid_h / 9)
    local canvas_h = px_per_hr * 9 + 14

    local mid_gap = 12
    local col_w = math.floor((inner_w - mid_gap) / 2)

    local show_now_line = (not self.is_locked) and (target_date == os.date("%Y-%m-%d"))
    local now_min = show_now_line and (tonumber(os.date("%H")) * 60) or nil
    local left_col = self:buildTimelineColumn(col_w, 6, 15, px_per_hr, timed_events, canvas_h, now_min)
    local right_col = self:buildTimelineColumn(col_w, 15, 23, px_per_hr, timed_events, canvas_h, now_min)

    local cols_row = HorizontalGroup:new{
        align = "top",
        left_col,
        HorizontalSpan:new{ width = math.floor(mid_gap / 2) },
        LineWidget:new{
            dimen = Geom:new{ w = Size.line.thin, h = px_per_hr * 9 },
            background = Blitbuffer.COLOR_GRAY,
        },
        HorizontalSpan:new{ width = mid_gap - math.floor(mid_gap / 2) - 1 },
        right_col,
    }

    table.insert(stack_children, cols_row)

    return FrameContainer:new{
        width = self.width,
        bordersize = 0,
        padding_left = pad,
        padding_right = pad,
        padding_top = 4,
        padding_bottom = 0,
        VerticalGroup:new(stack_children),
    }
end

-- Unified 1-Rectangle 7-Column Week View: centered headers, crisp alignment, clear spacing between events
function DashboardWidget:buildWeekView(pad, avail_h)
    local inner_w = self.width - pad * 2
    local mon = getMondayOfWeek(self.selected_date)
    local by_date = self:eventsByDateMap()
    local today_str = os.date("%Y-%m-%d")

    local outer_bdr = Size.border.default
    local div_w = Size.line.thin
    local box_w = inner_w
    local box_h = math.max(180, avail_h - 14)
    local inner_box_w = box_w - outer_bdr * 2
    local inner_box_h = box_h - outer_bdr * 2
    local base_col_w = math.floor((inner_box_w - div_w * 6) / 7)
    local last_col_w = inner_box_w - div_w * 6 - base_col_w * 6

    local hdr_h = 40
    local ev_gap = 8
    local row_items = { align = "top" }

    for i = 0, 6 do
        local cw = (i == 6) and last_col_w or base_col_w
        local d_str = shiftDate(mon, i)
        local dname = formatHumanDate(d_str, "%a"):upper()
        local dnum = formatHumanDate(d_str, "%d")
        local is_today = (d_str == today_str)
        local day_evs = by_date[d_str] or {}

        local pill_w = cw - 8
        local pill_h = hdr_h - 6
        local hdr_inner = VerticalGroup:new{
            align = "center",
            TextWidget:new{
                text = dname,
                face = Font:getFace("smallinfofont", 10),
                fgcolor = is_today and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY_3,
                bgcolor = is_today and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
                bold = true,
            },
            TextWidget:new{
                text = dnum,
                face = Font:getFace("cfont", 15),
                fgcolor = is_today and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK,
                bgcolor = is_today and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
                bold = true,
            },
        }

        local day_hdr = TouchBox:new{
            callback = function()
                self.selected_date = d_str
                self.active_tab = "today"
                self:rebuildUI()
                UIManager:setDirty(self, "ui")
            end,
            CenterContainer:new{
                dimen = Geom:new{ w = cw, h = hdr_h },
                FrameContainer:new{
                    width = pill_w,
                    height = pill_h,
                    bordersize = 0,
                    radius = 5,
                    background = is_today and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
                    padding = 0,
                    CenterContainer:new{
                        dimen = Geom:new{ w = pill_w, h = pill_h },
                        hdr_inner,
                    },
                },
            },
        }

        local card_w = cw - 10
        local card_bdr = Size.border.thin
        local card_pad_h = 4
        local card_inner_w = card_w - (card_bdr + card_pad_h) * 2
        local ev_children = { align = "center" }
        local ev_avail_h = inner_box_h - hdr_h - Size.line.thin - 16
        local used_ev_h = 0
        local shown = 0

        for j, ev in ipairs(day_evs) do
            local icon_file = sourceMeta(ev.source)
            local is_work = (ev.source == "WORK")
            local t_lbl = ev.allDay and "ALL" or (ev.startTime or "")
            local line_txt = (t_lbl ~= "" and (t_lbl .. " ") or "") .. (ev.title or "")

            local card_row = HorizontalGroup:new{
                align = "center",
                ImageWidget:new{
                    file = ICON_DIR .. icon_file,
                    width = 11,
                    height = 11,
                    alpha = true,
                },
                HorizontalSpan:new{ width = 4 },
                TextWidget:new{
                    text = line_txt,
                    face = Font:getFace("smallinfofont", 11),
                    bold = true,
                    max_width = math.max(20, card_inner_w - 16),
                },
            }
            local card_inner_h = card_row:getSize().h
            local ev_box = TouchBox:new{
                revert_flash = true,
                callback = function() self:openEventDetail(ev) end,
                FrameContainer:new{
                    width = card_w,
                    bordersize = card_bdr,
                    radius = 4,
                    background = is_work and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE,
                    padding_left = card_pad_h,
                    padding_right = card_pad_h,
                    padding_top = 5,
                    padding_bottom = 5,
                    LeftContainer:new{
                        dimen = Geom:new{ w = card_inner_w, h = card_inner_h },
                        card_row,
                    },
                },
            }
            local card_h = ev_box:getSize().h
            local need_more = (j < #day_evs) and 18 or 0
            if used_ev_h + card_h + need_more > ev_avail_h then
                table.insert(ev_children, CenterContainer:new{
                    dimen = Geom:new{ w = card_w, h = 16 },
                    TextWidget:new{
                        text = string.format("+%d more", #day_evs - shown),
                        face = Font:getFace("smallinfofont", 10),
                    },
                })
                used_ev_h = used_ev_h + 16
                break
            end
            if shown > 0 then
                table.insert(ev_children, vspace(ev_gap))
                used_ev_h = used_ev_h + ev_gap
            end
            table.insert(ev_children, ev_box)
            used_ev_h = used_ev_h + card_h
            shown = shown + 1
        end

        local ev_area = FrameContainer:new{
            width = cw,
            bordersize = 0,
            padding_left = 5,
            padding_right = 5,
            padding_top = 8,
            padding_bottom = 4,
            VerticalGroup:new(ev_children),
        }

        local col_stack = VerticalGroup:new{
            align = "center",
            day_hdr,
            LineWidget:new{
                dimen = Geom:new{ w = cw, h = Size.line.thin },
                background = Blitbuffer.COLOR_GRAY,
            },
            ev_area,
        }
        local fill_h = math.max(0, inner_box_h - col_stack:getSize().h)
        local col_final = VerticalGroup:new{
            align = "center",
            day_hdr,
            LineWidget:new{
                dimen = Geom:new{ w = cw, h = Size.line.thin },
                background = Blitbuffer.COLOR_GRAY,
            },
            ev_area,
            vspace(fill_h),
        }
        table.insert(row_items, col_final)

        if i < 6 then
            table.insert(row_items, LineWidget:new{
                dimen = Geom:new{ w = div_w, h = inner_box_h },
                background = Blitbuffer.COLOR_GRAY,
            })
        end
    end

    local outer_rect = FrameContainer:new{
        width = box_w,
        height = box_h,
        bordersize = outer_bdr,
        radius = 6,
        background = Blitbuffer.COLOR_WHITE,
        padding = 0,
        HorizontalGroup:new(row_items),
    }

    return FrameContainer:new{
        width = self.width,
        bordersize = 0,
        padding_left = pad,
        padding_right = pad,
        padding_top = 6,
        padding_bottom = 0,
        outer_rect,
    }
end

-- Month View: dot strictly BELOW date; side-by-side in Landscape, stacked in Portrait, spacious event cards
function DashboardWidget:buildMonthView(pad, avail_h)
    local inner_w = self.width - pad * 2
    local by_date = self:eventsByDateMap()
    local today_str = os.date("%Y-%m-%d")
    local is_land = self:isLandscape()

    local grid_area_w = is_land and math.floor(inner_w * 0.48) or inner_w
    local col_w = math.floor(grid_area_w / 7)
    local headers = { "MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN" }
    local hdr_items = { align = "center" }
    for _, h_lbl in ipairs(headers) do
        table.insert(hdr_items, CenterContainer:new{
            dimen = Geom:new{ w = col_w, h = 18 },
            TextWidget:new{
                text = h_lbl,
                face = Font:getFace("smallinfofont", 10),
                bold = true,
            },
        })
    end

    local first_ts = os.time({ year = self.view_year, month = self.view_month, day = 1, hour = 12 })
    local first_wday = tonumber(os.date("%w", first_ts))
    local lead_blanks = (first_wday == 0) and 6 or (first_wday - 1)
    local n_days = daysInMonth(self.view_year, self.view_month)
    local n_rows = math.ceil((lead_blanks + n_days) / 7)
    local cell_h = is_land and 52 or 44

    local grid_items = {
        align = "left",
        HorizontalGroup:new(hdr_items),
        LineWidget:new{
            dimen = Geom:new{ w = col_w * 7, h = Size.line.thin },
            background = Blitbuffer.COLOR_GRAY,
        },
        vspace(4),
    }

    local day_num = 1
    for r = 1, n_rows do
        local row_items = { align = "center" }
        for c = 1, 7 do
            local idx = (r - 1) * 7 + c
            if idx <= lead_blanks or day_num > n_days then
                table.insert(row_items, CenterContainer:new{
                    dimen = Geom:new{ w = col_w, h = cell_h },
                    vspace(1),
                })
            else
                local d_cur = day_num
                day_num = day_num + 1
                local ymd = string.format("%04d-%02d-%02d", self.view_year, self.view_month, d_cur)
                local has_evs = by_date[ymd] and #by_date[ymd] > 0
                local is_today = (ymd == today_str)
                local is_sel = (ymd == self.selected_date)

                local fg = is_today and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
                local bg = is_today and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
                local bdr = (not is_today and is_sel) and Size.border.default or 0

                local cell_w = col_w - 6
                local cell_inner_h = cell_h - 4
                local stack = VerticalGroup:new{
                    align = "center",
                    TextWidget:new{
                        text = tostring(d_cur),
                        face = Font:getFace("cfont", 14),
                        bold = is_today or is_sel or has_evs,
                        fgcolor = fg,
                        bgcolor = bg,
                    },
                    has_evs and TextWidget:new{
                        text = "•",
                        face = Font:getFace("smallinfofont", 10),
                        fgcolor = fg,
                        bgcolor = bg,
                    } or vspace(12),
                }

                table.insert(row_items, TouchBox:new{
                    callback = (self.selected_date ~= ymd) and function()
                        self.selected_date = ymd
                        self:rebuildUI()
                        UIManager:setDirty(self, "ui", self._body_region)
                    end or nil,
                    CenterContainer:new{
                        dimen = Geom:new{ w = col_w, h = cell_h },
                        FrameContainer:new{
                            width = cell_w,
                            height = cell_inner_h,
                            bordersize = bdr,
                            radius = 6,
                            background = bg,
                            padding = 0,
                            CenterContainer:new{
                                dimen = Geom:new{ w = cell_w - bdr * 2, h = cell_inner_h - bdr * 2 },
                                stack,
                            },
                        },
                    },
                })
            end
        end
        table.insert(grid_items, HorizontalGroup:new(row_items))
    end

    local grid = VerticalGroup:new(grid_items)
    local sel_evs = by_date[self.selected_date] or {}
    local list_w = is_land and (inner_w - col_w * 7 - 20) or inner_w

    local sel_items = {
        align = "left",
        TextWidget:new{
            text = "EVENTS  |  " .. formatHumanDate(self.selected_date, "%a, %d %b"):upper(),
            face = Font:getFace("smallinfofont", 12),
            bold = true,
        },
        vspace(4),
        LineWidget:new{
            dimen = Geom:new{ w = list_w, h = Size.line.medium },
            background = Blitbuffer.COLOR_BLACK,
        },
        vspace(10),
    }

    local time_col_w = 94
    local title_w = math.max(90, list_w - time_col_w - 58)
    local remaining_h = is_land and (avail_h - 52) or (avail_h - grid:getSize().h - 58)
    local used_ev_h = 0
    local month_ev_gap = 10

    if #sel_evs == 0 then
        local empty_txt = TextWidget:new{
            text = "No events scheduled.",
            face = Font:getFace("cfont", 15),
        }
        table.insert(sel_items, FrameContainer:new{
            width = list_w,
            bordersize = Size.border.thin,
            radius = 8,
            background = Blitbuffer.COLOR_GRAY_E,
            padding = 14,
            LeftContainer:new{
                dimen = Geom:new{ w = list_w - 30, h = empty_txt:getSize().h },
                empty_txt,
            },
        })
    else
        local shown = 0
        for i, ev in ipairs(sel_evs) do
            local icon_file = sourceMeta(ev.source)
            local is_work = (ev.source == "WORK")
            local t_str = ev.allDay and "ALL DAY" or ((ev.startTime or "") .. "-" .. (ev.endTime or ""))
            local card_bdr = is_work and Size.border.default or Size.border.thin
            local card_inner_w = list_w - (card_bdr + 10) * 2

            local card_row = HorizontalGroup:new{
                align = "center",
                ImageWidget:new{
                    file = ICON_DIR .. icon_file,
                    width = 15,
                    height = 15,
                    alpha = true,
                },
                HorizontalSpan:new{ width = 8 },
                FrameContainer:new{
                    width = time_col_w,
                    bordersize = 0,
                    padding = 0,
                    background = is_work and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE,
                    LeftContainer:new{
                        dimen = Geom:new{ w = time_col_w, h = 18 },
                        TextWidget:new{
                            text = t_str,
                            face = Font:getFace("smallinfofont", 12),
                            bold = true,
                            max_width = time_col_w,
                        },
                    },
                },
                HorizontalSpan:new{ width = 8 },
                TextBoxWidget:new{
                    text = ev.title or "(No title)",
                    face = Font:getFace("cfont", 15),
                    bold = true,
                    width = title_w,
                },
            }
            local card = TouchBox:new{
                revert_flash = true,
                callback = function() self:openEventDetail(ev) end,
                FrameContainer:new{
                    width = list_w,
                    bordersize = card_bdr,
                    radius = 7,
                    background = is_work and Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE,
                    padding_left = 10,
                    padding_right = 10,
                    padding_top = 9,
                    padding_bottom = 9,
                    LeftContainer:new{
                        dimen = Geom:new{ w = card_inner_w, h = card_row:getSize().h },
                        card_row,
                    },
                },
            }
            local ch = card:getSize().h
            local gap_before = (shown > 0) and month_ev_gap or 0
            local need_more = (i < #sel_evs) and 22 or 0
            if used_ev_h + gap_before + ch + need_more > remaining_h then
                if shown > 0 then
                    table.insert(sel_items, vspace(6))
                end
                table.insert(sel_items, TextWidget:new{
                    text = string.format("+ %d more event(s)", #sel_evs - shown),
                    face = Font:getFace("smallinfofont", 12),
                })
                break
            end
            if shown > 0 then
                table.insert(sel_items, vspace(month_ev_gap))
            end
            table.insert(sel_items, card)
            used_ev_h = used_ev_h + gap_before + ch
            shown = shown + 1
        end
    end

    local content_widget
    if is_land then
        content_widget = HorizontalGroup:new{
            align = "top",
            grid,
            HorizontalSpan:new{ width = 10 },
            LineWidget:new{
                dimen = Geom:new{ w = Size.line.thin, h = avail_h - 18 },
                background = Blitbuffer.COLOR_GRAY,
            },
            HorizontalSpan:new{ width = 9 },
            VerticalGroup:new(sel_items),
        }
    else
        content_widget = VerticalGroup:new{
            align = "left",
            grid,
            vspace(12),
            VerticalGroup:new(sel_items),
        }
    end

    return FrameContainer:new{
        width = self.width,
        bordersize = 0,
        padding_left = pad,
        padding_right = pad,
        padding_top = 8,
        padding_bottom = 0,
        content_widget,
    }
end

-- 2x2 Eisenhower Matrix View for TickTick Tasks
function DashboardWidget:buildTasksView(pad, avail_h)
    local inner_w = self.width - pad * 2
    local d = type(self.data) == "table" and self.data or {}

    if d.ticktickConnected ~= true then
        local msg_w = math.min(inner_w - 20, 560)
        local card = FrameContainer:new{
            width = msg_w,
            bordersize = Size.border.default,
            radius = 8,
            background = Blitbuffer.COLOR_GRAY_E,
            padding = 20,
            VerticalGroup:new{
                align = "center",
                TextWidget:new{
                    text = "Connect TickTick to Show Tasks",
                    face = Font:getFace("cfont", 18),
                    bold = true,
                },
                vspace(8),
                TextBoxWidget:new{
                    text = "Authorize TickTick once on your Cloudflare Worker (/ticktick/auth), then tap Refresh to load your Q1-Q4 Eisenhower Matrix.",
                    face = Font:getFace("cfont", 14),
                    width = msg_w - 40,
                },
            },
        }
        return CenterContainer:new{
            dimen = Geom:new{ w = self.width, h = avail_h },
            card,
        }
    end

    local qmap = self:tasksByQuadrant()
    local gap = 10
    local q_w = math.floor((inner_w - gap) / 2)
    local q_h = math.max(120, math.floor((avail_h - 14 - gap) / 2))

    local function buildQuadrantBox(q_idx)
        local meta = QUADRANT_META[q_idx]
        local tasks = qmap[q_idx] or {}
        local bdr = meta.dark and Size.border.default or Size.border.thin
        local inner_box_w = q_w - bdr * 2
        local inner_box_h = q_h - bdr * 2
        local hdr_h = 28
        local hdr_bg = meta.dark and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_E
        local hdr_fg = meta.dark and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK

        local hdr_lbl = string.format("%s (%d)", meta.title, #tasks)
        local hdr_row = HorizontalGroup:new{
            align = "center",
            TextWidget:new{
                text = hdr_lbl,
                face = Font:getFace("smallinfofont", 12),
                bold = true,
                fgcolor = hdr_fg,
                bgcolor = hdr_bg,
                max_width = inner_box_w - 74,
            },
        }
        local right_hint = TextWidget:new{
            text = "All >",
            face = Font:getFace("smallinfofont", 10),
            bold = true,
            fgcolor = hdr_fg,
            bgcolor = hdr_bg,
        }
        local hdr_spacer = math.max(6, inner_box_w - 16 - hdr_row:getSize().w - right_hint:getSize().w)
        local hdr_bar = TouchBox:new{
            revert_flash = true,
            callback = function() self:openQuadrantList(q_idx) end,
            FrameContainer:new{
                width = inner_box_w,
                height = hdr_h,
                bordersize = 0,
                background = hdr_bg,
                padding_left = 8,
                padding_right = 8,
                padding_top = 4,
                padding_bottom = 4,
                CenterContainer:new{
                    dimen = Geom:new{ w = inner_box_w - 16, h = hdr_h - 8 },
                    HorizontalGroup:new{
                        align = "center",
                        hdr_row,
                        HorizontalSpan:new{ width = hdr_spacer },
                        right_hint,
                    },
                },
            },
        }

        local list_children = { align = "left" }
        local list_avail_h = inner_box_h - hdr_h - Size.line.thin - 14
        local row_w = inner_box_w - 16
        local used_h = 0
        local shown = 0

        if #tasks == 0 then
            table.insert(list_children, TextWidget:new{
                text = "Clear! No tasks here.",
                face = Font:getFace("smallinfofont", 12),
                fgcolor = Blitbuffer.COLOR_GRAY_3,
            })
            used_h = 18
        else
            local today_str = os.date("%Y-%m-%d")
            local tom_str = shiftDate(today_str, 1)
            for idx, t in ipairs(tasks) do
                local due = formatDueBadge(t, today_str, tom_str)
                local inner_row_w = row_w - 14
                local due_w_widget = due and TextWidget:new{
                    text = due,
                    face = Font:getFace("smallinfofont", 10),
                    bold = true,
                    fgcolor = Blitbuffer.COLOR_GRAY_3,
                } or nil
                local due_reserved = due_w_widget and (due_w_widget:getSize().w + 8) or 0
                local title_w = math.max(50, inner_row_w - due_reserved - 4)
                local row_txt = TextWidget:new{
                    text = t.title or "(Untitled)",
                    face = Font:getFace("cfont", 13),
                    bold = (q_idx == 1),
                    max_width = title_w,
                }
                local row_grp = HorizontalGroup:new{
                    align = "center",
                    row_txt,
                }
                if due_w_widget then
                    local mid_gap = math.max(6, inner_row_w - row_txt:getSize().w - due_w_widget:getSize().w)
                    table.insert(row_grp, HorizontalSpan:new{ width = mid_gap })
                    table.insert(row_grp, due_w_widget)
                end

                local row_box = TouchBox:new{
                    revert_flash = true,
                    callback = function() self:openTaskDetail(t) end,
                    FrameContainer:new{
                        width = row_w,
                        bordersize = Size.border.thin,
                        radius = 4,
                        background = Blitbuffer.COLOR_WHITE,
                        padding_left = 6,
                        padding_right = 6,
                        padding_top = 4,
                        padding_bottom = 4,
                        LeftContainer:new{
                            dimen = Geom:new{ w = inner_row_w, h = row_grp:getSize().h },
                            row_grp,
                        },
                    },
                }

                local rh = row_box:getSize().h
                local row_gap = (shown > 0) and 5 or 0
                local need_more = (idx < #tasks) and 18 or 0
                if used_h + row_gap + rh + need_more > list_avail_h then
                    table.insert(list_children, vspace(4))
                    table.insert(list_children, TouchBox:new{
                        revert_flash = true,
                        callback = function() self:openQuadrantList(q_idx) end,
                        TextWidget:new{
                            text = string.format("+%d more (tap to view all)", #tasks - shown),
                            face = Font:getFace("smallinfofont", 11),
                            bold = true,
                        },
                    })
                    used_h = used_h + 18
                    break
                end

                if shown > 0 then
                    table.insert(list_children, vspace(5))
                end
                table.insert(list_children, row_box)
                used_h = used_h + row_gap + rh
                shown = shown + 1
            end
        end

        local list_area = FrameContainer:new{
            width = inner_box_w,
            bordersize = 0,
            padding_left = 8,
            padding_right = 8,
            padding_top = 7,
            padding_bottom = 5,
            VerticalGroup:new(list_children),
        }
        local col_stack = VerticalGroup:new{
            align = "left",
            hdr_bar,
            LineWidget:new{
                dimen = Geom:new{ w = inner_box_w, h = Size.line.thin },
                background = Blitbuffer.COLOR_GRAY,
            },
            list_area,
        }
        local fill_h = math.max(0, inner_box_h - col_stack:getSize().h)

        return FrameContainer:new{
            width = q_w,
            height = q_h,
            bordersize = bdr,
            radius = 6,
            background = Blitbuffer.COLOR_WHITE,
            padding = 0,
            VerticalGroup:new{
                align = "left",
                hdr_bar,
                LineWidget:new{
                    dimen = Geom:new{ w = inner_box_w, h = Size.line.thin },
                    background = Blitbuffer.COLOR_GRAY,
                },
                list_area,
                vspace(fill_h),
            },
        }
    end

    local top_row = HorizontalGroup:new{
        align = "top",
        buildQuadrantBox(1),
        HorizontalSpan:new{ width = gap },
        buildQuadrantBox(2),
    }
    local bot_row = HorizontalGroup:new{
        align = "top",
        buildQuadrantBox(3),
        HorizontalSpan:new{ width = gap },
        buildQuadrantBox(4),
    }

    return FrameContainer:new{
        width = self.width,
        bordersize = 0,
        padding_left = pad,
        padding_right = pad,
        padding_top = 6,
        padding_bottom = 0,
        VerticalGroup:new{
            align = "left",
            top_row,
            vspace(gap),
            bot_row,
        },
    }
end

function DashboardWidget:buildHabitsView(pad, avail_h)
    local inner_w = self.width - pad * 2
    local d_tbl = type(self.data) == "table" and self.data or {}
    if d_tbl.ticktickConnected ~= true then
        return CenterContainer:new{
            dimen = Geom:new{ w = self.width, h = avail_h },
            FrameContainer:new{
                width = math.min(540, inner_w),
                bordersize = Size.border.thick,
                radius = Size.radius.window,
                padding = 20,
                background = Blitbuffer.COLOR_WHITE,
                VerticalGroup:new{
                    align = "center",
                    TextWidget:new{
                        text = "TickTick Habits Not Connected",
                        face = Font:getFace("cfont", 18),
                        bold = true,
                    },
                    vspace(8),
                    TextBoxWidget:new{
                        text = "Connect TickTick on the worker and tap Refresh to view your daily habits here.",
                        face = Font:getFace("cfont", 13),
                        width = math.min(480, inner_w - 40),
                    },
                },
            },
        }
    end

    local habits = self:getFilteredHabits()
    if #habits == 0 then
        return CenterContainer:new{
            dimen = Geom:new{ w = self.width, h = avail_h },
            FrameContainer:new{
                width = math.min(520, inner_w),
                bordersize = Size.border.default,
                radius = 7,
                padding = 20,
                background = Blitbuffer.COLOR_WHITE,
                VerticalGroup:new{
                    align = "center",
                    TextWidget:new{
                        text = self.habit_filter == "today" and "No habits scheduled today" or "No habits found",
                        face = Font:getFace("cfont", 17),
                        bold = true,
                    },
                    vspace(6),
                    TextWidget:new{
                        text = "Tap All above or Refresh to check your TickTick habits.",
                        face = Font:getFace("smallinfofont", 12),
                        fgcolor = Blitbuffer.COLOR_GRAY_3,
                    },
                },
            },
        }
    end

    local is_land = self:isLandscape()
    local cols = is_land and 2 or 1
    local col_gap = 12
    local row_gap = 10
    local card_w = (cols == 2) and math.floor((inner_w - col_gap) / 2) or inner_w
    local card_h = 114

    -- Reserve pager space first to check whether pagination is needed
    local body_top_pad = 8
    local single_rows_max = math.max(1, math.floor((avail_h - body_top_pad * 2 + row_gap) / (card_h + row_gap)))
    local single_cap = single_rows_max * cols
    local needs_pager = (#habits > single_cap)
    local pager_h = needs_pager and 38 or 0
    local usable_h = math.max(card_h, avail_h - body_top_pad * 2 - pager_h)
    local rows_per_page = math.max(1, math.floor((usable_h + row_gap) / (card_h + row_gap)))
    local per_page = rows_per_page * cols
    local total_pages = math.max(1, math.ceil(#habits / per_page))
    self.habit_page = math.max(1, math.min(self.habit_page or 1, total_pages))

    local s_idx = (self.habit_page - 1) * per_page + 1
    local e_idx = math.min(#habits, s_idx + per_page - 1)

    local function buildHabitCard(h)
        local is_done = (h.completedToday == true)
        local is_real = (h.type == "Real")
        local goal = tonumber(h.goal) or 1
        local step = tonumber(h.step) or 1
        local val = tonumber(h.todayValue) or 0
        local is_saving = (self.saving_habit_id == h.id)
        local unit = (type(h.unit) == "string" and h.unit ~= "") and h.unit or "Count"
        local bdr = Size.border.default
        local box_inner_w = card_w - bdr * 2
        local pad_x = 12
        local inner_cw = box_inner_w - pad_x * 2

        local count_txt = is_real
            and string.format("%s/%s %s", fmtHabitNum(val), fmtHabitNum(goal), unit)
            or string.format("%d check-ins", tonumber(h.totalCheckIns) or 0)
        local badge = FrameContainer:new{
            bordersize = Size.border.thin,
            color = Blitbuffer.COLOR_GRAY,
            radius = 4,
            background = Blitbuffer.COLOR_GRAY_E,
            padding_left = 7,
            padding_right = 7,
            padding_top = 2,
            padding_bottom = 2,
            TextWidget:new{
                text = count_txt,
                face = Font:getFace("smallinfofont", 11),
                bold = true,
                fgcolor = Blitbuffer.COLOR_GRAY_3,
                bgcolor = Blitbuffer.COLOR_GRAY_E,
            },
        }
        local badge_w = badge:getSize().w
        local title_txt = TextWidget:new{
            text = h.name or "(Habit)",
            face = Font:getFace("cfont", 15),
            bold = true,
            max_width = math.max(70, inner_cw - badge_w - 10),
        }
        local top_gap = math.max(6, inner_cw - title_txt:getSize().w - badge_w)
        local top_row = HorizontalGroup:new{
            align = "center",
            title_txt,
            HorizontalSpan:new{ width = top_gap },
            badge,
        }

        local wk_gap = 6
        local wk_cell_w = math.max(24, math.floor((inner_cw - wk_gap * 6) / 7))
        local week_strip = buildHabitWeekStrip(h.weekDays or h.last7, h.todayWeekdayIdx, wk_cell_w, 24, wk_gap, 11)
        local upper_h = card_h - bdr * 2 - Size.line.medium - 30
        local upper_touch = TouchBox:new{
            revert_flash = true,
            callback = function() self:openHabitDetail(h) end,
            FrameContainer:new{
                width = box_inner_w,
                height = upper_h,
                bordersize = 0,
                background = Blitbuffer.COLOR_WHITE,
                padding_left = pad_x,
                padding_right = pad_x,
                padding_top = 8,
                padding_bottom = 4,
                VerticalGroup:new{
                    align = "center",
                    top_row,
                    vspace(7),
                    CenterContainer:new{
                        dimen = Geom:new{ w = inner_cw, h = week_strip:getSize().h },
                        week_strip,
                    },
                },
            },
        }

        local strip_lbl
        if is_saving then
            strip_lbl = "SAVING..."
        elseif is_done then
            strip_lbl = "DONE TODAY  (TAP TO VIEW / UNDO)"
        elseif is_real then
            strip_lbl = string.format("+%s %s  (%s/%s %s)", fmtHabitNum(step), (h.name or "STEP"):upper(), fmtHabitNum(val), fmtHabitNum(goal), unit)
        else
            strip_lbl = "TAP HERE TO MARK DONE"
        end

        local strip_bg = is_done and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_E
        local strip_fg = is_done and Blitbuffer.COLOR_WHITE or (is_saving and Blitbuffer.COLOR_GRAY_3 or Blitbuffer.COLOR_BLACK)
        local strip_btn = TouchBox:new{
            revert_flash = is_done,
            callback = (not is_saving) and function()
                if is_done then
                    self:openHabitDetail(h)
                else
                    local next_val = is_real and math.min(goal, val + step) or goal
                    local step_done = (not is_real) or (next_val >= goal)
                    self:triggerQuickHabitCheckin(h, {
                        value = next_val,
                        goal = goal,
                        status = step_done and 2 or 0,
                        stamp = h.todayStamp,
                        checkinId = h.checkinId,
                    })
                end
            end or nil,
            FrameContainer:new{
                width = box_inner_w,
                height = 30,
                bordersize = 0,
                padding = 0,
                background = strip_bg,
                CenterContainer:new{
                    dimen = Geom:new{ w = box_inner_w, h = 30 },
                    TextWidget:new{
                        text = strip_lbl,
                        face = Font:getFace("smallinfofont", 11),
                        bold = true,
                        fgcolor = strip_fg,
                        bgcolor = strip_bg,
                        max_width = inner_cw,
                    },
                },
            },
        }

        return FrameContainer:new{
            width = card_w,
            height = card_h,
            bordersize = bdr,
            radius = 7,
            background = Blitbuffer.COLOR_WHITE,
            padding = 0,
            VerticalGroup:new{
                align = "left",
                upper_touch,
                LineWidget:new{
                    dimen = Geom:new{ w = box_inner_w, h = Size.line.medium },
                    background = Blitbuffer.COLOR_BLACK,
                },
                strip_btn,
            },
        }
    end

    local grid_rows = { align = "left" }
    local idx = s_idx
    while idx <= e_idx do
        if cols == 2 and idx + 1 <= e_idx then
            table.insert(grid_rows, HorizontalGroup:new{
                align = "top",
                buildHabitCard(habits[idx]),
                HorizontalSpan:new{ width = col_gap },
                buildHabitCard(habits[idx + 1]),
            })
            idx = idx + 2
        else
            table.insert(grid_rows, buildHabitCard(habits[idx]))
            idx = idx + 1
        end
        if idx <= e_idx then
            table.insert(grid_rows, vspace(row_gap))
        end
    end

    if total_pages > 1 then
        local prev_p = makeChipButton("< Prev", 12, 4, 12, false, self.habit_page > 1, function()
            self.habit_page = math.max(1, self.habit_page - 1)
            self:rebuildUI()
            UIManager:setDirty(self, "ui")
        end)
        local next_p = makeChipButton("Next >", 12, 4, 12, false, self.habit_page < total_pages, function()
            self.habit_page = math.min(total_pages, self.habit_page + 1)
            self:rebuildUI()
            UIManager:setDirty(self, "ui")
        end)
        local pg_lbl = TextWidget:new{
            text = string.format("Page %d / %d (%d habits)", self.habit_page, total_pages, #habits),
            face = Font:getFace("smallinfofont", 12),
            bold = true,
        }
        local pg_gap_l = math.max(8, math.floor((inner_w - prev_p:getSize().w - next_p:getSize().w - pg_lbl:getSize().w) / 2))
        local pg_gap_r = math.max(8, inner_w - prev_p:getSize().w - next_p:getSize().w - pg_lbl:getSize().w - pg_gap_l)

        table.insert(grid_rows, vspace(8))
        table.insert(grid_rows, HorizontalGroup:new{
            align = "center",
            prev_p,
            HorizontalSpan:new{ width = pg_gap_l },
            pg_lbl,
            HorizontalSpan:new{ width = pg_gap_r },
            next_p,
        })
    end

    return FrameContainer:new{
        width = self.width,
        bordersize = 0,
        padding_left = pad,
        padding_right = pad,
        padding_top = body_top_pad,
        padding_bottom = 0,
        VerticalGroup:new(grid_rows),
    }
end

function DashboardWidget:buildBottomTabBar()
    local tabs = {
        { id = "today", label = "Today", icon_on = "tab_day_on.png", icon_off = "tab_day_off.png" },
        { id = "tomorrow", label = "Tomorrow", icon_on = "tab_day_on.png", icon_off = "tab_day_off.png" },
        { id = "week", label = "Week", icon_on = "tab_week_on.png", icon_off = "tab_week_off.png" },
        { id = "month", label = "Month", icon_on = "tab_month_on.png", icon_off = "tab_month_off.png" },
        { id = "tasks", label = "Tasks", icon_on = "tab_tasks_on.png", icon_off = "tab_tasks_off.png" },
        { id = "habits", label = "Habits", icon_on = "tab_habits_on.png", icon_off = "tab_habits_off.png" },
    }
    local bar_h = 54
    local n_tabs = #tabs
    local tab_w = math.floor((self.width - (n_tabs - 1)) / n_tabs)
    local row_items = { align = "center" }

    for idx, t in ipairs(tabs) do
        local is_act = (self.active_tab == t.id)
        local w = (idx == n_tabs) and (self.width - tab_w * (n_tabs - 1) - (n_tabs - 1)) or tab_w

        local item_box = VerticalGroup:new{
            align = "center",
            LineWidget:new{
                dimen = Geom:new{ w = w - 28, h = 3 },
                background = is_act and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
            },
            vspace(4),
            ImageWidget:new{
                file = ICON_DIR .. (is_act and t.icon_on or t.icon_off),
                width = 18,
                height = 18,
                alpha = true,
            },
            vspace(2),
            TextWidget:new{
                text = t.label,
                face = Font:getFace("cfont", 13),
                bold = is_act,
            },
        }

        table.insert(row_items, TouchBox:new{
            callback = (self.active_tab ~= t.id) and function()
                self.active_tab = t.id
                if t.id == "today" then
                    self.selected_date = os.date("%Y-%m-%d")
                elseif t.id == "tomorrow" then
                    self.selected_date = shiftDate(os.date("%Y-%m-%d"), 1)
                end
                self:rebuildUI()
                UIManager:setDirty(self, "ui")
            end or nil,
            CenterContainer:new{
                dimen = Geom:new{ w = w, h = bar_h },
                item_box,
            },
        })

        if idx < n_tabs then
            table.insert(row_items, LineWidget:new{
                dimen = Geom:new{ w = Size.line.thin, h = bar_h - 14 },
                background = Blitbuffer.COLOR_GRAY,
            })
        end
    end

    return VerticalGroup:new{
        align = "left",
        LineWidget:new{
            dimen = Geom:new{ w = self.width, h = Size.line.medium },
            background = Blitbuffer.COLOR_BLACK,
        },
        FrameContainer:new{
            width = self.width,
            height = bar_h,
            bordersize = 0,
            padding = 0,
            background = Blitbuffer.COLOR_WHITE,
            HorizontalGroup:new(row_items),
        },
    }
end

function DashboardWidget:buildLockFooter(pad)
    local inner_w = self.width - pad * 2
    local sync_lbl = (type(self.data) == "table" and type(self.data.syncedAtLabel) == "string" and self.data.syncedAtLabel ~= "")
        and ("Synced " .. self.data.syncedAtLabel)
        or "Not synced"
    local txt = "SCREENSAVER  |  " .. sync_lbl .. "  |  Press power button to wake"

    return VerticalGroup:new{
        align = "left",
        FrameContainer:new{
            width = self.width,
            bordersize = 0,
            padding_left = pad,
            padding_right = pad,
            padding_top = 0,
            padding_bottom = 0,
            LineWidget:new{
                dimen = Geom:new{ w = inner_w, h = Size.line.thin },
                background = Blitbuffer.COLOR_GRAY,
            },
        },
        CenterContainer:new{
            dimen = Geom:new{ w = self.width, h = 34 },
            TextWidget:new{
                text = txt,
                face = Font:getFace("smallinfofont", 12),
            },
        },
    }
end

function DashboardWidget:rebuildUI()
    local pad = 14
    local top_block
    if self.is_locked then
        top_block = FrameContainer:new{
            width = self.width,
            bordersize = 0,
            padding_left = pad,
            padding_right = pad,
            padding_top = 8,
            padding_bottom = 0,
            self:buildTopBar(pad),
        }
    else
        top_block = self:buildTopBar(pad)
    end

    local bottom_block = self.is_locked and self:buildLockFooter(pad) or self:buildBottomTabBar()
    local top_h = top_block:getSize().h
    local bottom_h = bottom_block:getSize().h
    local content_h = math.max(180, self.height - top_h - bottom_h)

    local body
    if not self.is_locked and self.active_tab == "week" then
        body = self:buildWeekView(pad, content_h)
    elseif not self.is_locked and self.active_tab == "month" then
        body = self:buildMonthView(pad, content_h)
    elseif not self.is_locked and self.active_tab == "tasks" then
        body = self:buildTasksView(pad, content_h)
    elseif not self.is_locked and self.active_tab == "habits" then
        body = self:buildHabitsView(pad, content_h)
    else
        body = self:buildDayTimeline(pad, content_h)
    end

    local bg_fill = FrameContainer:new{
        width = self.width,
        height = self.height,
        bordersize = 0,
        padding = 0,
        background = Blitbuffer.COLOR_WHITE,
        CenterContainer:new{
            dimen = Geom:new{ w = self.width, h = self.height },
            vspace(1),
        },
    }

    top_block.overlap_offset = { 0, 0 }
    body.overlap_offset = { 0, top_h }
    bottom_block.overlap_offset = { 0, self.height - bottom_h }
    self._top_region = Geom:new{ x = 0, y = 0, w = self.width, h = top_h }
    self._body_region = Geom:new{ x = 0, y = top_h, w = self.width, h = content_h }

    self[1] = OverlapGroup:new{
        dimen = Geom:new{ w = self.width, h = self.height },
        bg_fill,
        body,
        top_block,
        bottom_block,
    }
end

return DashboardWidget
