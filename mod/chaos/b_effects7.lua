-- Chaos effects, batch 7: Cursed Textures.
-- Every effect here has `batch = 7` so the test build (e_testonly.lua) can switch everything else off.

local C = Chaos

-- The face images are made from the player's own game by tools/make_faces.py and installed into this mod's
-- textures folder by tools/test_build.py. They are Nintendo's artwork, so they are never published: without
-- them this effect just says so and does nothing.
local FACES = {
    { tex = "chaos_face_mario", name = "Mario" },
    { tex = "chaos_face_peach", name = "Peach" },
    { tex = "chaos_face_bowser", name = "Bowser" },
    { tex = "chaos_face_toad", name = "Toad" },
    { tex = "chaos_face_wario", name = "Wario" },
    { tex = "chaos_face_waluigi", name = "Waluigi" },
}

local POPUP_FRAMES = 90   -- the big "All is ...!" message shows for 3 seconds

local hasFaces = nil

local function apply_face(entry)
    -- every player gets the same seed, so everyone sees the same face
    local face = FACES[(entry.seed % #FACES) + 1]
    local info = get_texture_info(face.tex)
    if info == nil then
        djui_chat_message_create("\\#ff8080\\Cursed Textures is missing its face images (the textures folder in the chaos mod folder).")
        return
    end
    for _, name in ipairs(C.CURSED_TEXTURES or {}) do texture_override_set(name, info) end
    entry.covered = true
    entry.face = face.name
    entry.startFrames = entry.frames   -- the effect's own clock counts down once per game frame
    djui_chat_message_create("\\#ff8080\\All is " .. face.name .. "!")
    play_sound(SOUND_OBJ_BOWSER_LAUGH, gGlobalSoundSource)
end

C.register({
    id = "cursed_textures", name = "Cursed Textures", kind = "hinder", duration = 20, scope = "world", batch = 7,
    defaultRarity = 3,
    -- the face images are made on the host's own PC from their ROM (tools/make_faces.py) and aren't in the public
    -- download, so without them the effect is never rolled or voted (players who join get the host's images)
    available = function()
        if hasFaces == nil then hasFaces = get_texture_info(FACES[1].tex) ~= nil end   -- checked once (a miss logs an error)
        return hasFaces
    end,
    label = function(entry) return entry.face and ("All is " .. entry.face .. "!") or nil end,
    onStart = function(entry) apply_face(entry) end,
    -- firing again while it runs (Auto mode does this a lot in the test build) picks a new face
    onAgain = function(entry) apply_face(entry) end,
    onEnd = function(entry)
        if not entry.covered then return end
        for _, name in ipairs(C.CURSED_TEXTURES or {}) do texture_override_reset(name) end
        entry.covered = false
    end,
    hud = function(entry, sw, sh)
        -- the HUD is drawn every rendered frame (thousands a second when uncapped), so time it by game frames
        if entry.face == nil or entry.frames < entry.startFrames - POPUP_FRAMES then return end
        local text = "All is " .. entry.face .. "!"
        local scale = 3 + 0.15 * math.sin(get_global_timer() / 3)
        local w = djui_hud_measure_text(text) * scale
        local x, y = (sw - w) / 2, sh * 0.32
        djui_hud_set_color(0, 0, 0, 200)
        djui_hud_print_text(text, x + 4, y + 4, scale)
        djui_hud_set_color(255, 60, 60, 255)
        djui_hud_print_text(text, x, y, scale)
    end,
})
