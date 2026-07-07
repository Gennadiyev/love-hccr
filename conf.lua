function love.conf(t)
    t.identity = "vinolove-dictation"
    -- declare the running major version so neither desktop 11.5 nor
    -- love-android 12.0 shows a compatibility warning
    local major = love.getVersion()
    t.version = (major >= 12) and "12.0" or "11.5"
    t.window.title = "听写大冒险"
    t.window.width = 1280
    t.window.height = 720
    t.window.resizable = true
    t.window.highdpi = true

    -- Go fullscreen on mobile so the game uses the whole screen (and, on
    -- Android, hides the system/navigation bars via immersive borderless mode).
    -- love._os is populated before conf() runs, so we can branch on it here.
    if love._os == "Android" or love._os == "iOS" then
        t.window.fullscreen = true
        t.window.fullscreentype = "desktop"
        t.window.borderless = true
    end

    t.modules.joystick = false
    t.modules.physics = false
end
