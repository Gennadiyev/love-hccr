local questions = {}

local json = require("lib.json")

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = love.math.random(i)
        t[i], t[j] = t[j], t[i]
    end
end

-- Loads and merges every questions/questions_*.json file.
function questions.load()
    local bank = {}
    local items = love.filesystem.getDirectoryItems("questions")
    table.sort(items)
    for _, name in ipairs(items) do
        if name:match("^questions_.*%.json$") or name == "questions.json" then
            local data = love.filesystem.read("questions/" .. name)
            if data then
                local ok, list = pcall(json.decode, data)
                if ok and type(list) == "table" then
                    for _, q in ipairs(list) do
                        if questions.valid(q) then
                            bank[#bank + 1] = q
                        end
                    end
                end
            end
        end
    end
    shuffle(bank)
    return bank
end

function questions.valid(q)
    if type(q.question) ~= "string" or type(q.answer) ~= "string" then
        return false
    end
    local blanks = select(2, q.question:gsub("?", "")) + select(2, q.question:gsub("？", ""))
    local chars = 0
    for _ in q.answer:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        chars = chars + 1
    end
    return blanks > 0 and blanks == chars
end

-- Splits a question string into segments: literal text and blank markers.
-- "晶莹??" -> { {text="晶莹"}, {blank=1}, {blank=2} }
function questions.segments(q)
    local segs, blankIndex, buf = {}, 0, {}
    for ch in q.question:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if ch == "?" or ch == "？" then
            if #buf > 0 then
                segs[#segs + 1] = { text = table.concat(buf) }
                buf = {}
            end
            blankIndex = blankIndex + 1
            segs[#segs + 1] = { blank = blankIndex }
        else
            buf[#buf + 1] = ch
        end
    end
    if #buf > 0 then
        segs[#segs + 1] = { text = table.concat(buf) }
    end
    return segs
end

-- Answer characters as a list: "剔透" -> {"剔","透"}
function questions.answerChars(q)
    local chars = {}
    for ch in q.answer:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        chars[#chars + 1] = ch
    end
    return chars
end

return questions
