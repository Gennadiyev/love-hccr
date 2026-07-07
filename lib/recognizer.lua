-- Backend-agnostic recognizer.
-- classify(box, expected) -> { {char="剔", score=0.93}, ... } (top-k, descending)
-- Backends: "native" (libhccr + ONNX Runtime via LuaJIT FFI) with "stub" fallback.
local recognizer = { backend = "stub", error = nil }

local ffi
local lib
local labels = {}
local TOPK = 5

local cdef = [[
int hccr_init(const void* model_data, size_t model_len);
int hccr_classify(const float* img, int k, int* out_idx, float* out_scores);
int hccr_num_classes(void);
const char* hccr_last_error(void);
]]

local function libCandidates()
    local t = {}
    if love.system.getOS() == "Android" then
        -- love-android puts the app's native lib dir on package.cpath
        for dir in package.cpath:gmatch("([^;]+)%?") do
            t[#t + 1] = dir .. "libhccr.so"
        end
        t[#t + 1] = "libhccr.so"
        t[#t + 1] = "hccr"
    end
    return t
end

local function loadNative()
    local ok
    ok, ffi = pcall(require, "ffi")
    if not ok then return false, "no ffi" end
    ffi.cdef(cdef)

    -- Preload onnxruntime so libhccr's DT_NEEDED resolves on Android.
    if love.system.getOS() == "Android" then
        for dir in package.cpath:gmatch("([^;]+)%?") do
            pcall(ffi.load, dir .. "libonnxruntime.so")
        end
        pcall(ffi.load, "onnxruntime")
    end

    local err
    for _, path in ipairs(libCandidates()) do
        local okL, res = pcall(ffi.load, path)
        if okL then
            lib = res
            break
        end
        err = tostring(res)
    end
    if not lib then return false, "ffi.load failed: " .. tostring(err) end

    local model = love.filesystem.read("model/hccr_full_int8.onnx")
    if not model then return false, "model file missing" end
    if lib.hccr_init(model, #model) ~= 0 then
        return false, "hccr_init: " .. ffi.string(lib.hccr_last_error())
    end

    local text = love.filesystem.read("model/labels.txt")
    if not text then return false, "labels.txt missing" end
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        labels[#labels + 1] = ch
    end
    local n = lib.hccr_num_classes()
    if #labels ~= n then
        return false, string.format("labels/model mismatch: %d chars vs %d classes", #labels, n)
    end
    return true
end

function recognizer.init()
    local ok, err = loadNative()
    if ok then
        recognizer.backend = "native"
    else
        recognizer.backend = "stub"
        recognizer.error = err
        print("[recognizer] native backend unavailable: " .. tostring(err))
    end
    return recognizer.backend
end

-- imageData: 96x96, ink=white(1.0) on black(0.0), from ink:toImageData()
function recognizer.classifyImage(imageData)
    local img = ffi.new("float[?]", 96 * 96)
    local i = 0
    for y = 0, 95 do
        for x = 0, 95 do
            local r = imageData:getPixel(x, y)
            img[i] = r * 255
            i = i + 1
        end
    end
    local idx = ffi.new("int[?]", TOPK)
    local scores = ffi.new("float[?]", TOPK)
    local n = lib.hccr_classify(img, TOPK, idx, scores)
    if n < 0 then
        print("[recognizer] classify error: " .. ffi.string(lib.hccr_last_error()))
        return {}
    end
    local out = {}
    for k = 0, n - 1 do
        out[#out + 1] = { char = labels[idx[k] + 1], score = scores[k] }
    end
    return out
end

-- expected: ground-truth char for this box (dictation target is known).
function recognizer.classify(box, expected)
    if recognizer.backend == "native" then
        return recognizer.classifyImage(box:toImageData())
    end
    -- stub: auto-accept when the Android native backend is unavailable
    return { { char = expected, score = 1.0 } }
end

function recognizer.matches(results, expected, k)
    k = k or TOPK
    for i = 1, math.min(k, #results) do
        if results[i].char == expected then
            return true, i
        end
    end
    return false
end

return recognizer
