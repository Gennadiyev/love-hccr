local questions = require("lib.questions")
local Ink = require("lib.ink")
local recognizer = require("lib.recognizer")
local TextBox = require("lib.textbox")

local FONT = "assets/fonts/Cubic_11.ttf"

local G = {
    bank = {},
    index = 0,
    q = nil,
    segs = {},
    boxes = {},          -- Ink boxes, ordered by blank index
    expected = {},       -- answer chars by blank index
    hintLevel = 0,
    solved = false,
    score = 0,
    feedback = nil,      -- transient message
    feedbackT = 0,
    activePointers = {}, -- pointer id -> box
    tb = {},             -- animated TextBoxes: def, pinyin, feedback, header
}

local fonts = {}
local buttons = {}
local S = 1       -- ui scale: screen height / 720
local BOX = 200   -- handwriting box size in scaled px, set in layout()

local function layout()
    local H = love.graphics.getHeight()
    local W = love.graphics.getWidth()
    S = H / 720
    -- Handwriting box: at least 1.6x the previous size, floored to a DPI-aware
    -- minimum so it stays finger-writable on dense phone screens. getDPIScale()
    -- is physical-px-per-logical-px, so a real-pixel finger target converts to
    -- (target / dpi) logical px; clamp to the viewport for very short screens.
    local dpi = love.window.getDPIScale()
    local minBox = math.min(480 / dpi, H * 0.5, W * 0.5)
    BOX = math.floor(math.max(220 * 1.6 * S, minBox))
    fonts.han = love.graphics.newFont(FONT, math.floor(96 * S))
    fonts.big = love.graphics.newFont(FONT, math.floor(140 * S))
    fonts.ui = love.graphics.newFont(FONT, math.floor(34 * S))
    fonts.small = love.graphics.newFont(FONT, math.floor(26 * S))
end

local function layoutQuestion()
    -- measure row width
    local w = 0
    for _, s in ipairs(G.segs) do
        w = w + (s.text and fonts.han:getWidth(s.text) or (BOX + 16 * S))
    end
    local x = (love.graphics.getWidth() - w) / 2
    local y = 220 * S
    local oldBoxes = G.boxes
    G.boxes = {}
    for _, s in ipairs(G.segs) do
        if s.text then
            s.x = x
            x = x + fonts.han:getWidth(s.text)
        else
            local box = Ink.new(x + 8 * S, y, BOX)
            local prev = oldBoxes[s.blank]
            if prev then
                -- preserve drawn strokes across resize (rescaled)
                local f = BOX / prev.size
                for _, st in ipairs(prev.strokes) do
                    for i = 1, #st do st[i] = st[i] * f end
                end
                box.strokes, box.accepted = prev.strokes, prev.accepted
            end
            G.boxes[s.blank] = box
            box.tb = TextBox.new{ pop = 1.7 }
            s.box = box
            x = x + BOX + 16 * S
        end
    end
end

local function nextQuestion()
    G.index = G.index % #G.bank + 1
    G.q = G.bank[G.index]
    G.segs = questions.segments(G.q)
    G.expected = questions.answerChars(G.q)
    G.hintLevel = 0
    G.solved = false
    G.boxes = {}
    layoutQuestion()
    if G.tb.def then
        G.tb.def:changeTextAnimate("释义：" .. G.q.definition)
        G.tb.pinyin:changeTextAnimate("拼音：" .. G.q.pinyin)
    end
end

local function setFeedback(msg)
    G.feedback, G.feedbackT = msg, 0
    if G.tb.feedback then G.tb.feedback:changeTextAnimate(msg) end
end

local function recognizeAll()
    if G.solved then return end
    local anyWrong, anyEmpty = false, false
    for i, box in ipairs(G.boxes) do
        if not box.accepted then
            if box:isEmpty() then
                anyEmpty = true
            else
                local results = recognizer.classify(box, G.expected[i])
                if recognizer.matches(results, G.expected[i]) then
                    box.accepted = G.expected[i]
                    if box.tb then box.tb:changeTextAnimate(box.accepted) end
                else
                    anyWrong = true
                    box:clear()
                end
            end
        end
    end
    local done = true
    for _, box in ipairs(G.boxes) do
        if not box.accepted then done = false end
    end
    if done then
        G.solved = true
        G.score = G.score + 1
        setFeedback("答对了！ " .. G.q.answer .. "  [" .. G.q.pinyin .. "]")
        if G.tb.header then G.tb.header:changeTextAnimate() end
    elseif anyWrong then
        setFeedback("有写错的字，再试试！")
    elseif anyEmpty then
        setFeedback("还有空格没写")
    end
end

local function makeButtons()
    local defs = {
        { label = "识别", action = recognizeAll },
        { label = "清除", action = function()
            for _, b in ipairs(G.boxes) do if not b.accepted then b:clear() end end
        end },
        { label = "提示", action = function()
            if G.q.hint and #G.q.hint > 0 then
                G.hintLevel = math.min(G.hintLevel + 1, #G.q.hint)
            else
                setFeedback("这道题没有提示")
            end
        end },
        { label = "下一题", action = nextQuestion },
    }
    buttons = {}
    local bw, bh, gap = 190 * S, 70 * S, 24 * S
    local total = #defs * bw + (#defs - 1) * gap
    local x = (love.graphics.getWidth() - total) / 2
    local y = love.graphics.getHeight() - bh - 32 * S
    for _, d in ipairs(defs) do
        buttons[#buttons + 1] = { x = x, y = y, w = bw, h = bh, label = d.label, action = d.action }
        x = x + bw + gap
    end
end

function love.load()
    love.graphics.setBackgroundColor(0.09, 0.10, 0.14)
    layout()
    recognizer.init()

    -- dev: TESTINK=1 love game -> classify synthesized strokes and quit
    if os.getenv("TESTINK") then
        local cases = {
            { name = "十", strokes = { { 20, 100, 180, 100 }, { 100, 20, 100, 180 } } },
            { name = "二", strokes = { { 40, 70, 160, 70 }, { 25, 140, 175, 140 } } },
            { name = "口", strokes = { { 50, 40, 50, 160 }, { 50, 40, 150, 40, 150, 160 }, { 50, 160, 150, 160 } } },
            { name = "人", strokes = { { 100, 30, 60, 170 }, { 100, 60, 150, 170 } } },
        }
        print("backend: " .. recognizer.backend)
        for _, case in ipairs(cases) do
            local box = Ink.new(0, 0, 200)
            box.strokes = case.strokes
            local results = recognizer.classify(box, case.name)
            local s = {}
            for i = 1, math.min(3, #results) do
                s[#s + 1] = string.format("%s(%.2f)", results[i].char, results[i].score)
            end
            print("ink " .. case.name .. " -> " .. table.concat(s, " "))
        end
        love.event.quit()
    end

    -- dev: TESTCHAR=乳 love game -> classify a font-rendered glyph and quit
    local testChar = os.getenv("TESTCHAR")
    if testChar then
        -- render near target size to avoid GPU minification aliasing
        local big = 160
        local c = love.graphics.newCanvas(big, big, { dpiscale = 1 })
        love.graphics.push("all")
        love.graphics.setCanvas(c)
        love.graphics.clear(0, 0, 0, 1)
        love.graphics.setColor(1, 1, 1, 1)
        local f = love.graphics.newFont(FONT, 80)
        love.graphics.setFont(f)
        love.graphics.printf(testChar, 0, (big - f:getHeight()) / 2, big, "center")
        love.graphics.pop()
        local bigData = c:newImageData()
        local minX, minY, maxX, maxY = big, big, -1, -1
        for y = 0, big - 1 do
            for x = 0, big - 1 do
                if bigData:getPixel(x, y) > 0.2 then
                    minX, maxX = math.min(minX, x), math.max(maxX, x)
                    minY, maxY = math.min(minY, y), math.max(maxY, y)
                end
            end
        end
        local bw, bh = maxX - minX + 1, maxY - minY + 1
        local side = math.max(bw, bh)
        local scale = 88 / side
        local out = love.graphics.newCanvas(96, 96, { dpiscale = 1 })
        love.graphics.push("all")
        love.graphics.setCanvas(out)
        love.graphics.clear(0, 0, 0, 1)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.translate(4 + (88 - bw * scale) / 2, 4 + (88 - bh * scale) / 2)
        love.graphics.scale(scale)
        love.graphics.draw(love.graphics.newImage(bigData), -minX, -minY)
        love.graphics.pop()
        local outData = out:newImageData()
        outData:encode("png", "testchar.png")
        print("backend: " .. recognizer.backend .. (recognizer.error and (" (" .. recognizer.error .. ")") or ""))
        print(string.format("glyph bbox: %d,%d - %d,%d scale=%.2f", minX, minY, maxX, maxY, scale))
        if recognizer.backend == "native" then
            for i, r in ipairs(recognizer.classifyImage(outData)) do
                print(string.format("top%d: %s p=%.3f", i, r.char, r.score))
            end
        end
        love.event.quit()
    end

    G.bank = questions.load()
    if #G.bank == 0 then
        G.bank = {
            { question = "??", answer = "龃龉", definition = "矛盾，抵触，分歧",
              pinyin = "ju3 yu3", hint = { "和牙齿似乎有点关系……？" } },
            { question = "晶莹??", answer = "剔透", definition = "形容物品光泽漂亮，连光线都能穿过",
              pinyin = "ti1 tou4", hint = {} },
        }
    end
    makeButtons()
    G.tb.def = TextBox.new()
    G.tb.pinyin = TextBox.new()
    G.tb.feedback = TextBox.new{ pop = 1.8 }
    G.tb.header = TextBox.new{ pop = 1.4 }
    nextQuestion()
end

local function pointerPressed(id, x, y)
    for _, b in ipairs(buttons) do
        if x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then
            b.action()
            return
        end
    end
    for _, box in ipairs(G.boxes) do
        if box:pressed(x, y) then
            G.activePointers[id] = box
            return
        end
    end
end

local function pointerMoved(id, x, y)
    local box = G.activePointers[id]
    if box then box:moved(x, y) end
end

local function pointerReleased(id)
    local box = G.activePointers[id]
    if box then box:released() end
    G.activePointers[id] = nil
end

function love.mousepressed(x, y, _, istouch) if not istouch then pointerPressed("mouse", x, y) end end
function love.mousemoved(x, y, _, _, istouch) if not istouch then pointerMoved("mouse", x, y) end end
function love.mousereleased(_, _, _, istouch) if not istouch then pointerReleased("mouse") end end
function love.touchpressed(id, x, y) pointerPressed(id, x, y) end
function love.touchmoved(id, x, y) pointerMoved(id, x, y) end
function love.touchreleased(id) pointerReleased(id) end

function love.resize()
    layout()
    makeButtons()
    if G.q then layoutQuestion() end
end

function love.update(dt)
    for _, t in pairs(G.tb) do t:update(dt) end
    for _, box in ipairs(G.boxes) do
        if box.tb then box.tb:update(dt) end
    end
    if G.feedback then
        G.feedbackT = G.feedbackT + dt
        if G.feedbackT > 3 then G.feedback = nil end
    end
    if os.getenv("SHOT") then
        G.shotT = (G.shotT or 0) + dt
        if G.shotT > 1.5 and not G.shotDone then
            G.shotDone = true
            love.graphics.captureScreenshot("shot.png")
        elseif G.shotT > 2.5 then
            love.event.quit()
        end
    end
end

function love.draw()
    local g = love.graphics
    local W = g.getWidth()
    local rowY = 220 * S
    local belowRow = rowY + BOX + 24 * S   -- below the (now larger) drawboard row

    g.setColor(1, 1, 1, 0.9)
    G.tb.def:draw(fonts.ui, 60 * S, 56 * S, W - 120 * S, "center", { 1, 1, 1, 0.9 })
    G.tb.pinyin:draw(fonts.ui, 60 * S, 108 * S, W - 120 * S, "center", { 0.7, 0.85, 1, 0.9 })

    g.setFont(fonts.han)
    for _, s in ipairs(G.segs) do
        if s.text then
            g.setColor(1, 1, 1, 1)
            g.print(s.text, s.x, rowY + (BOX - fonts.han:getHeight()) / 2)
        end
    end
    for _, box in ipairs(G.boxes) do
        box:draw(fonts.big)
    end

    if G.hintLevel > 0 then
        g.setFont(fonts.small)
        g.setColor(1, 0.9, 0.5, 0.95)
        for i = 1, G.hintLevel do
            g.printf("提示" .. i .. "：" .. G.q.hint[i], 60 * S,
                belowRow + (i - 1) * 34 * S, W - 120 * S, "center")
        end
    end

    if G.feedback then
        local fy = belowRow + (math.max(G.hintLevel, 0) + 1) * 40 * S
        G.tb.feedback:draw(fonts.ui, 60 * S, fy, W - 120 * S, "center",
            G.solved and { 0.55, 1, 0.6 } or { 1, 0.75, 0.55 })
    end

    for _, b in ipairs(buttons) do
        g.setColor(0.2, 0.24, 0.35, 1)
        g.rectangle("fill", b.x, b.y, b.w, b.h, 12 * S)
        g.setColor(1, 1, 1, 0.25)
        g.rectangle("line", b.x, b.y, b.w, b.h, 12 * S)
        g.setFont(fonts.ui)
        g.setColor(1, 1, 1, 1)
        g.printf(b.label, b.x, b.y + (b.h - fonts.ui:getHeight()) / 2, b.w, "center")
    end

    G.tb.header.text = "得分：" .. G.score .. "   题目：" .. G.index .. "/" .. #G.bank
        .. "   识别后端：" .. recognizer.backend
    local hw = fonts.small:getWidth(G.tb.header.text)
    G.tb.header:draw(fonts.small, 24 * S, 16 * S, hw, "left", { 1, 1, 1, 0.6 })
    g.setColor(1, 1, 1, 1)
end
