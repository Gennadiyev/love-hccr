-- Stroke capture + rendering for one handwriting box.
local ink = {}
ink.__index = ink

function ink.new(x, y, size)
    return setmetatable({
        x = x, y = y, size = size,
        strokes = {},        -- { {x1,y1,x2,y2,...}, ... } in box-local coords
        current = nil,
        accepted = nil,      -- recognized char once accepted
    }, ink)
end

function ink:contains(px, py)
    return px >= self.x and px <= self.x + self.size
       and py >= self.y and py <= self.y + self.size
end

function ink:pressed(px, py)
    if self.accepted or not self:contains(px, py) then return false end
    self.current = { px - self.x, py - self.y }
    self.strokes[#self.strokes + 1] = self.current
    return true
end

function ink:moved(px, py)
    if not self.current then return end
    local lx = math.min(math.max(px - self.x, 0), self.size)
    local ly = math.min(math.max(py - self.y, 0), self.size)
    local n = #self.current
    local dx, dy = lx - self.current[n - 1], ly - self.current[n]
    if dx * dx + dy * dy >= 4 then
        self.current[n + 1], self.current[n + 2] = lx, ly
    end
end

function ink:released()
    if self.current and #self.current < 4 then
        -- a tap: make it a dot
        local x, y = self.current[1], self.current[2]
        self.current[3], self.current[4] = x + 1, y + 1
    end
    self.current = nil
end

function ink:clear()
    self.strokes = {}
    self.current = nil
    self.accepted = nil
end

function ink:isEmpty()
    return #self.strokes == 0
end

-- Renders strokes the way Melnyk-Net expects: crop to ink bounding box,
-- pad to square, scale into 88x88, add 4px border -> 96x96 grayscale,
-- ink=white(255) on black(0).
function ink:toImageData()
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, s in ipairs(self.strokes) do
        for i = 1, #s, 2 do
            minX, maxX = math.min(minX, s[i]), math.max(maxX, s[i])
            minY, maxY = math.min(minY, s[i + 1]), math.max(maxY, s[i + 1])
        end
    end
    if minX > maxX then return nil end
    local penW = self.size * 0.045
    minX, minY = minX - penW / 2, minY - penW / 2
    maxX, maxY = maxX + penW / 2, maxY + penW / 2
    local bw, bh = maxX - minX, maxY - minY
    local side = math.max(bw, bh, 1)
    local scale = 88 / side
    local ox = 4 + (88 - bw * scale) / 2
    local oy = 4 + (88 - bh * scale) / 2

    local canvas = love.graphics.newCanvas(96, 96, { dpiscale = 1 })
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 1)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.translate(ox, oy)
    love.graphics.scale(scale)
    love.graphics.translate(-minX, -minY)
    love.graphics.setLineWidth(penW)
    love.graphics.setLineJoin("bevel")
    for _, s in ipairs(self.strokes) do
        if #s >= 4 then
            love.graphics.line(s)
        end
    end
    love.graphics.pop()
    return canvas:newImageData()
end

function ink:draw(font)
    local g = love.graphics
    g.setColor(1, 1, 1, 0.08)
    g.rectangle("fill", self.x, self.y, self.size, self.size, 8)
    g.setColor(1, 1, 1, 0.35)
    g.rectangle("line", self.x, self.y, self.size, self.size, 8)
    -- 米字格 guides
    g.setColor(1, 1, 1, 0.10)
    g.line(self.x, self.y + self.size / 2, self.x + self.size, self.y + self.size / 2)
    g.line(self.x + self.size / 2, self.y, self.x + self.size / 2, self.y + self.size)
    g.line(self.x, self.y, self.x + self.size, self.y + self.size)
    g.line(self.x + self.size, self.y, self.x, self.y + self.size)

    if self.accepted then
        g.setColor(0.55, 1, 0.6, 0.95)
        local prev = g.getFont()
        g.setFont(font)
        local ty = self.y + (self.size - font:getHeight()) / 2
        local sc = self.tb and self.tb.scale or 1
        local cx, cy = self.x + self.size / 2, self.y + self.size / 2
        g.push()
        g.translate(cx, cy)
        g.scale(sc)
        g.translate(-cx, -cy)
        g.printf(self.accepted, self.x, ty, self.size, "center")
        g.pop()
        g.setFont(prev)
    else
        g.setColor(0.95, 0.95, 1, 1)
        g.setLineWidth(self.size * 0.045)
        g.setLineJoin("bevel")
        for _, s in ipairs(self.strokes) do
            if #s >= 4 then
                local pts = {}
                for i = 1, #s, 2 do
                    pts[#pts + 1] = self.x + s[i]
                    pts[#pts + 1] = self.y + s[i + 1]
                end
                g.line(pts)
            end
        end
    end
    g.setColor(1, 1, 1, 1)
end

return ink
