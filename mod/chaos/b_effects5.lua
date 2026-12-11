-- Chaos effects, batch 5: 24 Hinders. Camera tricks, Mario oddities, drains and enemy changes.
-- Every effect here has `batch = 5` so the test build (e_testonly.lua) can switch everything else off.
-- Hook order reminder: onBeforeMario (controls) -> Mario moves (onBeforePhys before each step) -> onMario.

local C = Chaos

local function is_local(m) return m.playerIndex == 0 end
local function in_air(m) return (m.action & ACT_FLAG_AIR) ~= 0 end
local function swimming(m) return (m.action & ACT_FLAG_SWIMMING) ~= 0 end
local function grounded(m) return not in_air(m) and not swimming(m) end

-- angles for sins/coss must fit in a signed 16-bit number
local function s16(a)
    a = math.floor(a) % 0x10000
    if a >= 0x8000 then a = a - 0x10000 end
    return a
end

-- objects that count as enemies (same idea as Gravity Well and Enemy Freeze)
local ENEMY_INTERACT = INTERACT_BOUNCE_TOP | INTERACT_BOUNCE_TOP2 | INTERACT_HIT_FROM_BELOW | INTERACT_KOOPA
    | INTERACT_DAMAGE | INTERACT_SHOCK | INTERACT_FLAME | INTERACT_SNUFIT_BULLET
local function is_enemy(o) return (o.oInteractType & ENEMY_INTERACT) ~= 0 end

local function for_each_enemy_near(m, radius, fn)
    for _, list in ipairs({ OBJ_LIST_PUSHABLE, OBJ_LIST_GENACTOR }) do
        local o = obj_get_first(list)
        while o ~= nil do
            local nxt = obj_get_next(o)
            if is_enemy(o) then
                local dx, dy, dz = o.oPosX - m.pos.x, o.oPosY - m.pos.y, o.oPosZ - m.pos.z
                if dx * dx + dz * dz < radius * radius and math.abs(dy) < radius then fn(o) end
            end
            o = nxt
        end
    end
end

------------------------------------------------------------------------------------------------ CAMERA
-- All camera effects share the "camera" group, so a new one replaces the old one.
-- A frozen camera (camera_freeze) stops the game moving it but still draws from gLakituState.pos/focus,
-- so Spinning Camera and Zoom drive those themselves. Only your own camera is touched.

-- Keep the stick camera-relative while the game isn't moving the camera. The game turns the stick into a
-- direction using camera.yaw, which must point from Mario towards the camera (pushing up = away from it).
local function aim_controls(m)
    if m.area == nil or m.area.camera == nil then return end
    m.area.camera.yaw = atan2s(gLakituState.pos.z - m.pos.z, gLakituState.pos.x - m.pos.x)
end

-- place the camera `dist` away from Mario at angle `yaw`, without going through walls
local function orbit_camera(m, yaw, dist, height)
    local fx, fy, fz = m.pos.x, m.pos.y + 150, m.pos.z
    local dx, dy, dz = sins(s16(yaw)) * dist, height, coss(s16(yaw)) * dist
    local hit = collision_find_surface_on_ray(fx, fy, fz, dx, dy, dz, 10)
    local px, py, pz = fx + dx, fy + dy, fz + dz
    if hit ~= nil and hit.surface ~= nil then
        -- stop just in front of the wall
        px, py, pz = fx + (hit.hitPos.x - fx) * 0.9, fy + (hit.hitPos.y - fy) * 0.9, fz + (hit.hitPos.z - fz) * 0.9
    end
    gLakituState.pos.x, gLakituState.pos.y, gLakituState.pos.z = px, py, pz
    gLakituState.focus.x, gLakituState.focus.y, gLakituState.focus.z = fx, fy, fz
    aim_controls(m)
end

-- the camera's current angle and distance from Mario, to start from where it already is
local function camera_start(m, entry)
    local dx, dz = gLakituState.pos.x - m.pos.x, gLakituState.pos.z - m.pos.z
    entry.yaw = atan2s(dz, dx)
    entry.dist = math.max(500, math.min(1600, math.sqrt(dx * dx + dz * dz)))
end

C.register({
    id = "tilted_screen", name = "Tilted Screen", kind = "hinder", duration = 20, group = "camera", batch = 5,
    defaultRarity = 4,
    onStart = function(entry)
        entry.roll = ((entry.seed % 2 == 0) and 1 or -1) * (0x1800 + entry.seed % 0x1000)
    end,
    onMario = function(m, entry)
        if is_local(m) then gLakituState.keyDanceRoll = entry.roll end
    end,
    onEnd = function() gLakituState.keyDanceRoll = 0 end,
})

C.register({
    id = "camera_shake", name = "Camera Shake", kind = "hinder", duration = 15, group = "camera", batch = 5,
    defaultRarity = 5,
    onStart = function(entry) entry.tick = 0 end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        entry.tick = entry.tick + 1
        -- a hard jolt every 0.5-1.3 seconds (Earthquake is a constant rumble instead)
        if entry.tick >= (entry.next or 0) then
            entry.next = entry.tick + 15 + math.random(0, 25)
            set_camera_shake_from_hit(SHAKE_LARGE_DAMAGE)
        end
    end,
})

C.register({
    id = "camera_freeze", name = "Camera Freeze", kind = "hinder", duration = 12, group = "camera", batch = 5,
    defaultRarity = 3,
    label = function() return "the camera stopped following you" end,
    onMario = function(m)
        if is_local(m) then camera_freeze(); aim_controls(m) end
    end,
    onEnd = function() camera_unfreeze() end,
})

C.register({
    id = "spinning_camera", name = "Spinning Camera", kind = "hinder", duration = 20, group = "camera", batch = 5,
    defaultRarity = 4,
    onMario = function(m, entry)
        if not is_local(m) then return end
        if entry.yaw == nil then
            camera_start(m, entry)
            entry.dir = (entry.seed % 2 == 0) and 1 or -1   -- clockwise or anti-clockwise
        end
        entry.yaw = entry.yaw + entry.dir * 0x70             -- a full turn about every 20 seconds
        camera_freeze()
        orbit_camera(m, entry.yaw, entry.dist, 250)
    end,
    onEnd = function() camera_unfreeze() end,
})

C.register({
    id = "zoom_camera", name = "Zoom In and Out", kind = "hinder", duration = 20, group = "camera", batch = 5,
    defaultRarity = 4,
    onMario = function(m, entry)
        if not is_local(m) then return end
        if entry.yaw == nil then camera_start(m, entry); entry.tick = 0 end
        entry.tick = entry.tick + 1
        -- slowly from right up close to far away and back (about 8 seconds each way)
        local t = (1 - math.cos(entry.tick / 75)) / 2
        local dist = 250 + t * 2300
        camera_freeze()
        orbit_camera(m, entry.yaw, dist, 80 + dist * 0.3)
    end,
    onEnd = function() camera_unfreeze() end,
})

------------------------------------------------------------------------------------------------ MARIO

-- Invisible: every player's Mario is hidden (only the shadow gives you away)
C.register({
    id = "invisible_mario", name = "Invisible Mario", kind = "hinder", duration = 20, batch = 5,
    defaultRarity = 4,
    onMario = function(m)
        m.marioObj.header.gfx.node.flags = m.marioObj.header.gfx.node.flags | GRAPH_RENDER_INVISIBLE
    end,
    onEnd = function()
        for i = 0, MAX_PLAYERS - 1 do
            local o = gMarioStates[i].marioObj
            if o ~= nil then o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_INVISIBLE end
        end
    end,
})

-- Wrong Way: Mario's model faces backwards, but he still moves the way you push (looks only)
C.register({
    id = "wrong_way", name = "Wrong Way Mario", kind = "hinder", duration = 20, group = "facing", batch = 5,
    defaultRarity = 5,
    onMario = function(m)
        m.marioObj.header.gfx.angle.y = s16(m.marioObj.header.gfx.angle.y + 0x8000)
    end,
})

C.register({
    id = "spinning_mario", name = "Spinning Mario", kind = "hinder", duration = 15, group = "facing", batch = 5,
    defaultRarity = 4,
    onMario = function(m)
        if is_local(m) then m.faceAngle.y = s16(m.faceAngle.y + 0x180) end
    end,
})

-- Moonwalk: walking moves you backwards (velocity is flipped before the move, so walls still stop you)
C.register({
    id = "moonwalk", name = "Moonwalk", kind = "hinder", duration = 15, group = "speed", batch = 5,
    defaultRarity = 4,
    onBeforePhys = function(m)
        if is_local(m) and grounded(m) and (m.action == ACT_WALKING or m.action == ACT_HOLD_WALKING) then
            m.vel.x = -m.vel.x * 0.7
            m.vel.z = -m.vel.z * 0.7
        end
    end,
})

C.register({
    id = "always_running", name = "Always Running", kind = "hinder", duration = 20, group = "speed", batch = 5,
    defaultRarity = 5,
    label = function() return "no walking allowed" end,
    onMario = function(m)
        if is_local(m) and (m.action == ACT_WALKING or m.action == ACT_HOLD_WALKING) and m.forwardVel < 48 then
            m.forwardVel = 48
        end
    end,
})

C.register({
    id = "random_trips", name = "Random Trips", kind = "hinder", duration = 20, batch = 5,
    defaultRarity = 5,
    onMario = function(m)
        if is_local(m) and m.action == ACT_WALKING and m.forwardVel > 20 and math.random(1, 45) == 1 then
            set_mario_action(m, ACT_STOMACH_SLIDE_STOP, 0)
        end
    end,
})

-- Ground Pound Every Fall: Z is pressed for you whenever you start falling
C.register({
    id = "ground_pound_fall", name = "Ground Pound Every Fall", kind = "hinder", duration = 18, batch = 5,
    defaultRarity = 4,
    onBeforeMario = function(m)
        if is_local(m) and in_air(m) and m.vel.y < 0 and m.action ~= ACT_GROUND_POUND then
            m.controller.buttonPressed = m.controller.buttonPressed | Z_TRIG
        end
    end,
})

-- Tiny Hops: every jump is a little hop (Heavy Gravity and Rubber Legs already cover heavier/random jumps)
C.register({
    id = "tiny_hops", name = "Tiny Hops", kind = "hinder", duration = 18, group = "jump", batch = 5,
    defaultRarity = 5,
    onMario = function(m, entry)
        if not is_local(m) then return end
        if m.action ~= entry.lastAction and in_air(m) and m.vel.y > 18 then m.vel.y = 18 end
        entry.lastAction = m.action
    end,
})

C.register({
    id = "stuck_crouching", name = "Stuck Crouching", kind = "hinder", duration = 12, group = "controls", batch = 5,
    defaultRarity = 4,
    label = function() return "Z is stuck down" end,
    onBeforeMario = function(m)
        if is_local(m) then m.controller.buttonDown = m.controller.buttonDown | Z_TRIG end
    end,
})

------------------------------------------------------------------------------------------- DRAINS

-- Health Drain: lose a wedge every 4 seconds, but it never takes your last one
C.register({
    id = "health_drain", name = "Health Drain", kind = "hinder", duration = 20, batch = 5,
    defaultRarity = 4,
    onStart = function(entry) entry.tick = 0 end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        entry.tick = entry.tick + 1
        if entry.tick % 120 == 0 and m.health > 0x200 then
            m.health = m.health - 0x100
            play_sound(SOUND_MARIO_ATTACKED, gGlobalSoundSource)
        end
    end,
})

C.register({
    id = "coin_drain", name = "Coin Drain", kind = "hinder", duration = 20, batch = 5,
    defaultRarity = 5,
    onStart = function(entry) entry.tick = 0 end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        entry.tick = entry.tick + 1
        if entry.tick % 30 == 0 and m.numCoins > 0 then m.numCoins = m.numCoins - 1 end
    end,
})

-- Lose a Life: the opposite of 1-Up. Never goes below 1 life.
C.register({
    id = "lose_life", name = "Lose a Life", kind = "hinder", duration = 0, batch = 5,
    defaultRarity = 3,
    onMario = function(m)
        if is_local(m) and m.numLives > 1 then
            m.numLives = m.numLives - 1
            play_sound(SOUND_MENU_CAMERA_BUZZ, gGlobalSoundSource)   -- not the 1-Up sound, that sounds like a gain
        end
    end,
})

-- Random Cap: your cap keeps switching between normal, wing, metal and vanish
local CAP_BITS = MARIO_VANISH_CAP | MARIO_METAL_CAP | MARIO_WING_CAP
local CAP_CHOICES = { 0, MARIO_WING_CAP, MARIO_METAL_CAP, MARIO_VANISH_CAP }
C.register({
    id = "random_cap", name = "Random Cap", kind = "hinder", duration = 20, batch = 5,
    defaultRarity = 4,
    onStart = function(entry) entry.tick = 0 end,
    onMario = function(m, entry)
        if not is_local(m) or (m.flags & MARIO_CAP_ON_HEAD) == 0 then return end
        entry.tick = entry.tick + 1
        if entry.tick % 60 == 1 then
            m.flags = (m.flags & ~CAP_BITS) | MARIO_NORMAL_CAP | CAP_CHOICES[math.random(1, #CAP_CHOICES)]
            m.capTimer = 70
        end
    end,
    onEnd = function()
        local m = gMarioStates[0]
        m.flags = m.flags & ~CAP_BITS
        m.capTimer = 0
    end,
})

-- Instant Death: one random player just dies
C.register({
    id = "instant_death", name = "Instant Death", kind = "hinder", duration = 0, target = "random", batch = 5,
    defaultRarity = 2,
    onMario = function(m)
        if not is_local(m) or m.health < 0x100 then return end
        m.health = 0xFF
        m.hurtCounter = 0
        m.healCounter = 0
        set_mario_action(m, swimming(m) and ACT_WATER_DEATH or ACT_STANDING_DEATH, 0)
    end,
})

------------------------------------------------------------------------------------------- MUSIC

-- Music Speed: the level music plays very slow or very fast (your game only)
C.register({
    id = "music_speed", name = "Music Speed", kind = "hinder", duration = 20, scope = "world", batch = 5,
    defaultRarity = 4,
    label = function(entry) return (entry.fast and "very fast" or "very slow") end,
    onStart = function(entry)
        entry.fast = (entry.seed % 2 == 0)
        entry.orig = sequence_player_get_tempo(SEQ_PLAYER_LEVEL)
    end,
    onMario = function(m, entry)
        if not is_local(m) or entry.orig == nil or entry.orig <= 0 then return end
        sequence_player_set_tempo(SEQ_PLAYER_LEVEL, math.floor(entry.orig * (entry.fast and 1.8 or 0.45)))
    end,
    onEnd = function(entry)
        if entry.orig ~= nil and entry.orig > 0 then sequence_player_set_tempo(SEQ_PLAYER_LEVEL, entry.orig) end
    end,
})

------------------------------------------------------------------------------------------- ENEMIES

-- Double Speed: every moving object in the level (not players) has its speed doubled every frame, the same
-- method the Chaos Edition reference mod uses (our own code). Our old enemy filter only matched a few enemy
-- types, so this now covers every object list except moving platforms. Objects that never reset their own
-- speed would keep doubling, so the speed is capped.
local SPEED_LISTS = { OBJ_LIST_DESTRUCTIVE, OBJ_LIST_GENACTOR, OBJ_LIST_PUSHABLE, OBJ_LIST_LEVEL, OBJ_LIST_DEFAULT }
local SPEED_CAP = 60
C.register({
    id = "enemy_double_speed", name = "Enemies Double Speed", kind = "hinder", duration = 20, scope = "world",
    batch = 5, defaultRarity = 5,
    onMario = function(m, entry)
        if not is_local(m) then return end
        for _, list in ipairs(SPEED_LISTS) do
            local o = obj_get_first(list)
            while o ~= nil do
                local v = o.oForwardVel
                if v ~= 0 and math.abs(v) < SPEED_CAP then
                    o.oForwardVel = math.max(-SPEED_CAP, math.min(SPEED_CAP, v * 2))
                end
                o = obj_get_next(o)
            end
        end
    end,
})

-- All Enemies Giant and Random Object Sizes change sizes just before each object is drawn, because many
-- enemies (Goombas, for one) set their own size every frame. Hitboxes grow with giant enemies; for random
-- sizes it's looks only.
local giantOn, randomSizesOn, statueOn = false, false, false
local statues = {}   -- Statue Enemies: saved state per enemy
local randomSizes = {}
local hitboxBase = {}
local scaleBase = {}

local function scaled(o, field, factor)
    -- the enemy may reset its hitbox each frame or not, so remember the base unless we set the value ourselves
    local rec = hitboxBase[o]
    if rec == nil then rec = {}; hitboxBase[o] = rec end
    if rec[field .. "Set"] ~= o[field] then rec[field] = o[field] end
    o[field] = rec[field] * factor
    rec[field .. "Set"] = o[field]
end

-- The game only runs HOOK_ON_OBJECT_RENDER for objects whose hookRender is switched on (it starts off), so
-- while one of these effects runs, switch it on for every object in the level (or just enemies for Giant and
-- Statue). Leaving it on afterwards is harmless: the hook returns straight away when no effect needs it.
local ALL_LISTS = { OBJ_LIST_DESTRUCTIVE, OBJ_LIST_GENACTOR, OBJ_LIST_PUSHABLE, OBJ_LIST_LEVEL, OBJ_LIST_DEFAULT,
    OBJ_LIST_SURFACE, OBJ_LIST_POLELIKE, OBJ_LIST_UNIMPORTANT }
hook_event(HOOK_UPDATE, function()
    if not giantOn and not randomSizesOn and not statueOn then return end
    for _, list in ipairs(ALL_LISTS) do
        local o = obj_get_first(list)
        while o ~= nil do
            if o.hookRender == 0 and (randomSizesOn or is_enemy(o)) then o.hookRender = 1 end
            o = obj_get_next(o)
        end
    end
end)

hook_event(HOOK_ON_OBJECT_RENDER, function(o)
    if not giantOn and not randomSizesOn and not statueOn then return end
    if obj_has_behavior_id(o, id_bhvMario) ~= 0 then return end
    if statueOn and is_enemy(o) then
        -- the game moves animations on while drawing, so hold them on the first frame right here
        local a = o.header.gfx.animInfo
        a.animFrame, a.prevAnimFrame, a.animFrameAccelAssist = 0, 0, 0
        local st = statues[o]
        if st ~= nil and o.behavior == st.bhv then
            o.header.gfx.pos.x, o.header.gfx.pos.y, o.header.gfx.pos.z = st.x, st.y, st.z
        end
    end
    local s = 1
    if giantOn and is_enemy(o) then
        s = 2.5
        scaled(o, "hitboxRadius", 2.5)
        scaled(o, "hitboxHeight", 2.5)
    end
    if randomSizesOn then
        local r = randomSizes[o]
        if r == nil then r = 0.4 + math.random() * 1.8; randomSizes[o] = r end
        s = s * r
    end
    if s ~= 1 then
        -- same base-tracking as hitboxes, or objects that never reset their size would grow every frame
        local g = o.header.gfx.scale
        local rec = scaleBase[o]
        if rec == nil or rec.set ~= g.x then
            rec = { x = g.x, y = g.y, z = g.z }
            scaleBase[o] = rec
        end
        g.x, g.y, g.z = rec.x * s, rec.y * s, rec.z * s
        rec.set = g.x
    end
end)

-- put every resized object back to its own size
local function restore_sizes()
    for o, rec in pairs(scaleBase) do
        if o.header.gfx.scale.x == rec.set then
            o.header.gfx.scale.x, o.header.gfx.scale.y, o.header.gfx.scale.z = rec.x, rec.y, rec.z
        end
    end
    scaleBase = {}
end

C.register({
    id = "giant_enemies", name = "All Enemies Giant", kind = "hinder", duration = 20, scope = "world",
    group = "sizes", batch = 5, defaultRarity = 4,
    onStart = function() giantOn = true; hitboxBase = {} end,
    onEnd = function()
        giantOn = false
        -- put hitboxes back to their base size
        for o, rec in pairs(hitboxBase) do
            if rec.hitboxRadius ~= nil then o.hitboxRadius = rec.hitboxRadius end
            if rec.hitboxHeight ~= nil then o.hitboxHeight = rec.hitboxHeight end
        end
        hitboxBase = {}
        restore_sizes()
    end,
})

C.register({
    id = "random_sizes", name = "Random Object Sizes", kind = "hinder", duration = 20, scope = "world",
    group = "sizes", batch = 5, defaultRarity = 4,
    onStart = function() randomSizesOn = true; randomSizes = {} end,
    onEnd = function() randomSizesOn = false; randomSizes = {}; restore_sizes() end,
})

-- Statue Enemies: every enemy in the level freezes in place (position and animation), can't be defeated, and
-- hurts Mario when touched. Making them a plain "damage" object does both: Mario can't stomp or punch a damage
-- object, and touching one knocks him back. Each enemy's real type, damage and position are saved first and
-- put back when the effect ends.
local function restore_statues()
    for o, st in pairs(statues) do
        if o.activeFlags ~= 0 and o.behavior == st.bhv then
            o.oInteractType, o.oDamageOrCoinValue = st.itype, st.dmg
        end
    end
    statues = {}
end
hook_event(HOOK_UPDATE, function()
    if not statueOn then return end
    for _, list in ipairs(ALL_LISTS) do
        local o = obj_get_first(list)
        while o ~= nil do
            local st = statues[o]
            if st ~= nil and (o.activeFlags == 0 or o.behavior ~= st.bhv) then st = nil end   -- slot reused
            if st == nil and is_enemy(o) then
                st = { bhv = o.behavior, itype = o.oInteractType, dmg = o.oDamageOrCoinValue,
                    x = o.oPosX, y = o.oPosY, z = o.oPosZ }
                statues[o] = st
            end
            if st ~= nil then
                o.oPosX, o.oPosY, o.oPosZ = st.x, st.y, st.z
                o.oForwardVel, o.oVelX, o.oVelY, o.oVelZ = 0, 0, 0, 0
                o.oInteractType = INTERACT_DAMAGE
                if o.oDamageOrCoinValue < 1 then o.oDamageOrCoinValue = 1 end
            end
            o = obj_get_next(o)
        end
    end
end)

C.register({
    id = "enemy_frozen_pose", name = "Statue Enemies", kind = "hinder", duration = 20, scope = "world", batch = 5,
    defaultRarity = 4,
    onStart = function() restore_statues(); statueOn = true end,
    onEnd = function() statueOn = false; restore_statues() end,
})
