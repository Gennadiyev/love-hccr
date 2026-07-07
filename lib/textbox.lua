-- An animated text element. When its text changes it pops to a larger scale
-- and springs back to 1.0 with a natural overshoot/bounce.
--
--   local tb = TextBox.new{ pop = 1.6 }
--   tb:setText("hi")            -- animates only when the text actually changes
--   tb:changeTextAnimate("hi")  -- always (re)triggers the bounce
--   tb:update(dt)               -- advance the spring
--   tb:draw(font, x, y, w, align, color)   -- printf, scaled about its centre
local TextBox = {}
TextBox.__index = TextBox

function TextBox.new(opts)
    opts = opts or {}
    return setmetatable({
        text = opts.text or "",
        pop = opts.pop or 1.6,       -- scale it jumps to on change
        stiffness = opts.stiffness or 220,
        damping = opts.damping or 13,
        scale = 1,
        vel = 0,
    }, TextBox)
end

-- Trigger the pop-and-bounce, optionally replacing the text.
function TextBox:changeTextAnimate(newText)
    if newText ~= nil then self.text = newText end
    self.scale = self.pop
    self.vel = 0
end

-- Replace the text; only animates if it actually differs.
function TextBox:setText(newText)
    newText = newText or ""
    if newText ~= self.text then
        self:changeTextAnimate(newText)
    end
end

-- Critically-ish damped spring toward scale = 1.
function TextBox:update(dt)
    if dt > 0.05 then dt = 0.05 end  -- clamp so a hitch can't launch the spring
    local force = -self.stiffness * (self.scale - 1) - self.damping * self.vel
    self.vel = self.vel + force * dt
    self.scale = self.scale + self.vel * dt
    if math.abs(self.scale - 1) < 0.001 and math.abs(self.vel) < 0.001 then
        self.scale, self.vel = 1, 0
    end
end

-- printf the text within [x, x+w], scaled about the block's centre.
function TextBox:draw(font, x, y, w, align, color)
    local g = love.graphics
    g.setFont(font)
    local _, lines = font:getWrap(self.text, w)
    local th = font:getHeight() * math.max(#lines, 1)
    local cx, cy = x + w / 2, y + th / 2
    g.push()
    g.translate(cx, cy)
    g.scale(self.scale)
    g.translate(-cx, -cy)
    if color then g.setColor(color) end
    g.printf(self.text, x, y, w, align)
    g.pop()
end

return TextBox
