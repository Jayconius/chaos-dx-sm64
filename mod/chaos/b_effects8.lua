-- Chaos effects, batch 8: 13 Hinders and 1 Help from the "should work" list, plus Water Bomb Ambush.
-- Every effect here has `batch = 8` so the test build (e_testonly.lua) can switch everything else off.
-- Hook order reminder: onBeforeMario (controls) -> Mario moves (onBeforePhys before each step) -> onMario.

local C = Chaos

local function is_local(m) return m.playerIndex == 0 end
local function in_air(m) return (m.action & ACT_FLAG_AIR) ~= 0 end
local function swimming(m) return (m.action & ACT_FLAG_SWIMMING) ~= 0 end
local function grounded(m) return not in_air(m) and not swimming(m) end

-- clear every button and the stick for this frame (the game hasn't read them yet in onBeforeMario)
local function block_controls(m)
    local c = m.controller
    c.stickX, c.stickY, c.stickMag = 0, 0, 0
    c.buttonPressed, c.buttonDown = 0, 0
end

------------------------------------------------------------------------------------------- TOAD'S TUTORIAL
-- A very long, very pointless tutorial from Toad. You can't move until you've pressed A through every page,
-- and each page waits a moment before A works, so mashing only helps so much.
local TUTORIAL = {
    { "Hey Mario! It's me, Toad!", "Let me teach you how to play!" },
    { "To walk, push the Control Stick.", "To stop walking, stop pushing it." },
    { "To jump, press A.", "Did you know you can also jump?" },
    { "To jump higher, jump again", "after you land. Exciting!" },
    { "Coins are round and yellow.", "Some coins are red. Some are blue." },
    { "Red coins are like yellow coins,", "but red. Remember that." },
    { "If you fall in a pit, you might", "lose a life. Try not to do that." },
    { "Health is shown by the pie.", "Do not eat the pie." },
    { "Water is wet. Lava is hot.", "Please don't mix them up." },
    { "To read a sign, stand in front", "of it and press B. Like this one!" },
    { "Stars are important. Get stars.", "Stars are shiny. Shiny is good." },
    { "Bowser is the bad guy.", "He is big and green and grumpy." },
    { "Thank you for listening!", "Now, let's go over it all again..." },
    { "...just kidding! Bye!", "(Press A to finally move again.)" },
}
local TUTORIAL_WAIT = 4   -- frames before A works on each page (short: fast mashing gets you out quicker)

C.register({
    id = "toad_tutorial", name = "Toad's Tutorial", kind = "hinder", duration = 60, batch = 8, defaultRarity = 3,
    label = function(entry)
        if (entry.page or 1) > #TUTORIAL then return "done" end
        return "page " .. (entry.page or 1) .. " of " .. #TUTORIAL
    end,
    onStart = function(entry)
        entry.page, entry.wait = 1, TUTORIAL_WAIT
        play_sound(SOUND_MENU_MESSAGE_APPEAR, gGlobalSoundSource)
    end,
    onBeforeMario = function(m, entry)
        if not is_local(m) or entry.page > #TUTORIAL then return end
        if entry.wait <= 0 and (m.controller.buttonPressed & A_BUTTON) ~= 0 then
            entry.page, entry.wait = entry.page + 1, TUTORIAL_WAIT
            play_sound(SOUND_MENU_MESSAGE_NEXT_PAGE, gGlobalSoundSource)
        end
        block_controls(m)
    end,
    onMario = function(m, entry)
        if is_local(m) and entry.wait > 0 then entry.wait = entry.wait - 1 end
    end,
    hud = function(entry, sw, sh)
        local page = TUTORIAL[entry.page or 1]
        if page == nil then return end
        local bw, bh = math.min(sw - 80, 900), 190
        local bx, by = (sw - bw) / 2, sh - bh - 40
        djui_hud_set_color(0, 0, 0, 210)
        djui_hud_render_rect(bx, by, bw, bh)
        -- Toad's face, if this PC made the face images (tools/make_faces.py)
        local face = get_texture_info("chaos_face_toad")
        local tx = bx + 24
        if face ~= nil then
            djui_hud_set_color(255, 255, 255, 255)
            djui_hud_render_texture(face, bx + 20, by + 31, 2, 2)
            tx = bx + 170
        end
        djui_hud_set_color(255, 255, 255, 255)
        djui_hud_print_text("Toad:", tx, by + 20, 1.2)
        djui_hud_print_text(page[1], tx, by + 65, 1.2)
        djui_hud_print_text(page[2], tx, by + 105, 1.2)
        local blink = (entry.wait or 0) <= 0 and (get_global_timer() // 15) % 2 == 0
        djui_hud_set_color(255, 220, 80, blink and 255 or 90)
        djui_hud_print_text("A  (" .. entry.page .. "/" .. #TUTORIAL .. ")", bx + bw - 170, by + bh - 45, 1)
    end,
})

------------------------------------------------------------------------------------------------ MOVEMENT
-- Wall Runner: run or jump into a wall and Mario grabs it and runs straight up it, tipped sideways with his
-- running animation (the idea comes from the WallClimber mod in Reference Mods; this is our own code).
-- Push the stick left or right to run sideways along the wall (straight sideways holds your height).
-- He keeps climbing until the top, where he rolls over the edge (a very tall wall lets go after 4 seconds),
-- and A kicks off the wall. It's a Hinder because every wall grabs you, wanted or not.
local ACT_CHAOS_WALL_RUN = allocate_mario_action(ACT_FLAG_AIR | ACT_FLAG_MOVING | ACT_GROUP_AIRBORNE)
local WALL_RUN_MAX = 120
local wallMisses = {}
local wallSide = {}   -- -1 (running left) .. 1 (running right), for tilting the body

hook_mario_action(ACT_CHAOS_WALL_RUN, function(m)
    if m.actionTimer == 0 then wallMisses[m.playerIndex] = 0 end
    set_mario_anim_with_accel(m, MARIO_ANIM_RUNNING, 0x30000)
    m.particleFlags = m.particleFlags | PARTICLE_DUST
    m.actionTimer = m.actionTimer + 1
    m.peakHeight = m.pos.y   -- no fall damage from a wall run
    local yaw = m.faceAngle.y
    if (m.input & INPUT_A_PRESSED) ~= 0 and m.actionTimer > 3 then
        -- kick off the wall, away from it
        m.faceAngle.y = yaw + 0x8000
        m.vel.y, m.forwardVel = 52, 24
        return set_mario_action(m, ACT_WALL_KICK_AIR, 0)
    end
    -- follow the wall if it curves
    if m.wall ~= nil then
        yaw = atan2s(-m.wall.normal.z, -m.wall.normal.x)
        m.faceAngle.y = yaw
    end
    -- the stick steers along the wall: straight up, sideways, or anything between
    local tx, tz = coss(yaw), -sins(yaw)        -- along the wall, to Mario's right
    local side = 0
    if m.intendedMag > 4 then
        side = (sins(m.intendedYaw) * tx + coss(m.intendedYaw) * tz) * math.min(1, m.intendedMag / 32)
    end
    wallSide[m.playerIndex] = side
    -- climb at a steady speed (less when running sideways, which just holds your height);
    -- a wall run lasts at most about 4 seconds
    local climb = 32 * (1 - math.abs(side))
    m.vel.y = math.max(m.vel.y - 1, climb > 2 and climb or -2)
    if m.actionTimer > WALL_RUN_MAX then
        m.forwardVel = -12
        return set_mario_action(m, ACT_FREEFALL, 0)
    end
    -- press gently into the wall so it stays touching, plus the sideways run
    m.forwardVel = 0
    m.vel.x = sins(yaw) * 6 + tx * side * 34
    m.vel.z = coss(yaw) * 6 + tz * side * 34
    local step = perform_air_step(m, 0)
    if step == AIR_STEP_LANDED then return set_mario_action(m, ACT_FREEFALL_LAND, 0) end
    -- no wall in front any more: reached the top, roll over the edge
    -- (checked over 3 frames in a row, so a seam or gap in the wall doesn't count as the top)
    local hit = collision_find_surface_on_ray(m.pos.x, m.pos.y + 60, m.pos.z, sins(yaw) * 120, 0, coss(yaw) * 120, 10)
    if hit == nil or hit.surface == nil then
        wallMisses[m.playerIndex] = (wallMisses[m.playerIndex] or 0) + 1
        if wallMisses[m.playerIndex] >= 3 then
            if math.abs(side) > 0.5 then
                -- ran off the end of the wall: carry on in that direction
                m.faceAngle.y = atan2s(tz * side, tx * side)
                m.forwardVel = 30
                return set_mario_action(m, ACT_FREEFALL, 0)
            end
            m.vel.y, m.forwardVel = 38, 16
            return set_mario_action(m, ACT_FORWARD_ROLLOUT, 0)
        end
    else
        wallMisses[m.playerIndex] = 0
    end
    return false
end)

-- tip the body over so he runs up the wall (every player's game does this, so everyone sees it)
hook_event(HOOK_MARIO_UPDATE, function(m)
    if m.action == ACT_CHAOS_WALL_RUN then
        local a = m.marioObj.header.gfx.angle
        -- lean the body towards the way he's running along the wall (right is negative roll here)
        a.x, a.y, a.z = -0x4000, m.faceAngle.y, math.floor(-(wallSide[m.playerIndex] or 0) * 0x2000)
        -- the run's up-and-down bob would push him in and out of the wall once he's tipped over
        m.marioObj.header.gfx.animInfo.animYTrans = 0
        -- feet on the wall: the game keeps Mario about 50 units away from walls
        local g = m.marioObj.header.gfx.pos
        g.x, g.z = m.pos.x + sins(m.faceAngle.y) * 40, m.pos.z + coss(m.faceAngle.y) * 40
    end
end)

local NO_WALL_RUN = {}
for _, a in ipairs({ ACT_LEDGE_GRAB, ACT_FLYING, ACT_CHAOS_WALL_RUN, ACT_SHOT_FROM_CANNON }) do NO_WALL_RUN[a] = true end

C.register({
    id = "wall_runner", name = "Wall Runner", kind = "hinder", duration = 20, batch = 8, defaultRarity = 4,
    label = function() return "walls grab you" end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        entry.cool = math.max(0, (entry.cool or 0) - 1)
        if entry.lastAction == ACT_CHAOS_WALL_RUN and m.action ~= ACT_CHAOS_WALL_RUN then entry.cool = 15 end
        entry.lastAction = m.action
        if entry.cool > 0 or m.wall == nil or swimming(m) or NO_WALL_RUN[m.action]
            or (m.action & ACT_FLAG_RIDING_SHELL) ~= 0 or m.heldObj ~= nil then return end
        local nx, nz = m.wall.normal.x, m.wall.normal.z
        if sins(m.faceAngle.y) * nx + coss(m.faceAngle.y) * nz > -0.4 then return end   -- must face the wall
        local airborne = m.pos.y > m.floorHeight + 4
        if not airborne and m.forwardVel < 12 then return end   -- on the ground, only when running into it
        m.faceAngle.y = atan2s(-nz, -nx)
        m.vel.y = math.min(55, 28 + math.abs(m.forwardVel) / 3)
        if not airborne then m.pos.y = m.pos.y + 5 end
        set_mario_action(m, ACT_CHAOS_WALL_RUN, 0)
    end,
})

C.register({
    id = "teleport_sky", name = "Teleport into the Sky", kind = "hinder", duration = 0, batch = 8, defaultRarity = 3,
    onMario = function(m)
        if not is_local(m) then return end
        local y = m.pos.y + 3000
        local ceil = find_ceil_height(m.pos.x, m.pos.y + 80, m.pos.z)
        if ceil < y + 200 then y = ceil - 250 end   -- don't put them inside a ceiling
        if y < m.pos.y + 300 then return end         -- indoors with a low ceiling: nothing to do
        m.pos.y = y
        m.vel.x, m.vel.y, m.vel.z = 0, 0, 0
        set_mario_action(m, ACT_FREEFALL, 0)          -- peakHeight is left alone: the fall hurts
        play_sound(SOUND_MARIO_WAAAOOOW, m.marioObj.header.gfx.cameraToObject)
    end,
})

-- Bowser laughs as you go, and again when you arrive (the warp can cut the first laugh short)
local laughOnArrive = false
hook_event(HOOK_ON_WARP, function()
    if laughOnArrive then
        laughOnArrive = false
        play_sound(SOUND_OBJ_BOWSER_LAUGH, gGlobalSoundSource)
    end
end)

C.register({
    id = "respawn_castle", name = "Respawn to Castle", kind = "hinder", duration = 0, batch = 8, defaultRarity = 1,
    onMario = function(m)
        if not is_local(m) then return end
        play_sound(SOUND_OBJ_BOWSER_LAUGH, gGlobalSoundSource)
        laughOnArrive = true
        warp_to_level(LEVEL_CASTLE_GROUNDS, 1, 0)
    end,
})

-- Stick Only Goes One Way: the stick only works in one direction (up, down, left or right, picked each time
-- it fires; everyone gets the same one). Pushing any other way does nothing.
local ONE_WAY = {
    { name = "up", x = 0, y = 1 }, { name = "down", x = 0, y = -1 },
    { name = "left", x = -1, y = 0 }, { name = "right", x = 1, y = 0 },
}
C.register({
    id = "stick_one_way", name = "Stick Only Goes One Way", kind = "hinder", duration = 15, group = "controls",
    batch = 8, defaultRarity = 4,
    label = function(entry) return "stick only goes " .. ONE_WAY[(entry.seed % 4) + 1].name end,
    onBeforeMario = function(m, entry)
        if not is_local(m) then return end
        local d = ONE_WAY[(entry.seed % 4) + 1]
        local c = m.controller
        -- keep only the part of the stick pointing the allowed way
        local amount = math.max(0, c.stickX * d.x + c.stickY * d.y)
        c.stickX, c.stickY = d.x * amount, d.y * amount
        c.stickMag = math.min(64, amount)
    end,
})

C.register({
    id = "shell_ride", name = "Shell Ride", kind = "hinder", duration = 0, batch = 8, defaultRarity = 3,
    onMario = function(m)
        if not is_local(m) or m.riddenObj ~= nil or swimming(m) then return end
        local shell = spawn_sync_object(id_bhvKoopaShell, E_MODEL_KOOPA_SHELL, m.pos.x, m.pos.y, m.pos.z, nil)
        if shell == nil then return end
        -- what the game does when you jump on a shell yourself (it still breaks when it hits something)
        mario_drop_held_object(m)
        m.interactObj, m.usedObj, m.riddenObj = shell, shell, shell
        shell.oInteractStatus = INT_STATUS_INTERACTED
        play_shell_music()
        set_mario_action(m, in_air(m) and ACT_RIDING_SHELL_FALL or ACT_RIDING_SHELL_GROUND, 0)
    end,
})

------------------------------------------------------------------------------------------------ SPAWNS
-- Spawned enemies are shared with every player. They stay for the effect's time, then vanish in a puff of
-- smoke: the player who spawned them deletes them and tells everyone else's game to do the same.
local function spawn_around(m, entry, bhv, model, count, radius, height)
    entry.spawned = entry.spawned or {}
    for k = 1, count do
        local a = (k / count) * 0x10000 + math.random(0, 0x1000)
        local x, z = m.pos.x + sins(a) * radius, m.pos.z + coss(a) * radius
        local floorY = find_floor_height(x, m.pos.y + 300, z)
        if floorY < -10000 then x, z, floorY = m.pos.x, m.pos.z, m.floorHeight end   -- no floor there: use yours
        local o = spawn_sync_object(bhv, model, x, math.max(floorY, m.pos.y) + height, z, nil)
        if o ~= nil then table.insert(entry.spawned, { obj = o, bhv = o.behavior }) end
    end
end

local function despawn_all(entry)
    for _, s in ipairs(entry.spawned or {}) do
        local o = s.obj
        if o.activeFlags ~= 0 and o.behavior == s.bhv then
            spawn_non_sync_object(id_bhvMistCircParticleSpawner, E_MODEL_MIST, o.oPosX, o.oPosY, o.oPosZ, nil)
            obj_mark_for_deletion(o)
            network_send_object(o, true)
        end
    end
    entry.spawned = {}
end

C.register({
    id = "scuttlebug_ambush", name = "Scuttlebug Ambush", kind = "hinder", duration = 30, batch = 8, defaultRarity = 4,
    onMario = function(m, entry)
        if not is_local(m) or entry.spawned ~= nil then return end
        spawn_around(m, entry, id_bhvScuttlebug, E_MODEL_SCUTTLEBUG, 3, 350, 900)
        play_sound(SOUND_OBJ_GOOMBA_ALERT, gGlobalSoundSource)
    end,
    onEnd = despawn_all,
})

-- Mario Goombas: ordinary Goombas wearing Mario's model. A Goomba's own walk doesn't fit Mario's body (he walked
-- on his bottom), so just before each one is drawn we give it Mario's real walking animation. That animation is
-- copied out of the player's own game by tools/make_faces.py (local-data/b_anim_mario_walk.lua, never published)
-- and registered here. Without it, they borrow your Mario's current animation instead (they copy what you do).
local WALK = nil
local function load_walk()
    if WALK ~= nil or Chaos.MARIO_WALK_ANIM == nil then return end
    local w = Chaos.MARIO_WALK_ANIM
    smlua_anim_util_register_animation("chaos_mario_walk", w.flags, w.yDivisor, w.startFrame,
        w.loopStart, w.loopEnd, w.values, w.index)
    WALK = w
end
load_walk()

-- Mario's model leans his body using player 1's lean (towards the stick), and a Goomba wearing it reads YOUR
-- lean. So while a Mario Goomba is drawn the lean is set to nothing, and it's put back before your own Mario is
-- drawn (and before your Mario moves, so his movement never notices).
local savedLean = nil
local function restore_lean()
    if savedLean == nil then return end
    local b = gMarioStates[0].marioBodyState
    b.torsoAngle.x, b.torsoAngle.y, b.torsoAngle.z = savedLean[1], savedLean[2], savedLean[3]
    b.headAngle.x, b.headAngle.y, b.headAngle.z = savedLean[4], savedLean[5], savedLean[6]
    savedLean = nil
end
local function clear_lean()
    local b = gMarioStates[0].marioBodyState
    if savedLean == nil then
        savedLean = { b.torsoAngle.x, b.torsoAngle.y, b.torsoAngle.z, b.headAngle.x, b.headAngle.y, b.headAngle.z }
    end
    b.torsoAngle.x, b.torsoAngle.y, b.torsoAngle.z = 0, 0, 0
    b.headAngle.x, b.headAngle.y, b.headAngle.z = 0, 0, 0
end
hook_event(HOOK_BEFORE_MARIO_UPDATE, function(m) if m.playerIndex == 0 then restore_lean() end end)

-- Mario Goombas are angrier than normal Goombas: they spot you from 3000 units away (normal: 500), chase faster
-- (24, normal 20, Mario runs at 32) and never give up and walk home. Close up, the normal Goomba chase takes over.
local MG_RANGE, MG_SPEED = 3000, 24
local function mario_goomba_chase(o)
    o.oHomeX, o.oHomeY, o.oHomeZ = o.oPosX, o.oPosY, o.oPosZ   -- wherever it is counts as home: never turns back
    local p = nearest_player_to_object(o)
    if p == nil or o.oAction ~= GOOMBA_ACT_WALK then return end
    local d = dist_between_objects(o, p)
    if d > MG_RANGE then return end
    local yaw = obj_angle_to_object(o, p)
    o.oGoombaTargetYaw = yaw
    o.oMoveAngleYaw = approach_s16_symmetric(o.oMoveAngleYaw, yaw, 0x500)
    o.oFaceAngleYaw = o.oMoveAngleYaw
    o.oGoombaRelativeSpeed = MG_SPEED
    o.oForwardVel = MG_SPEED * o.oGoombaScale
end

hook_event(HOOK_UPDATE, function()
    local me = gMarioStates[0].marioObj
    if me ~= nil and me.hookRender == 0 then me.hookRender = 1 end
    local o = obj_get_first_with_behavior_id(id_bhvGoomba)
    while o ~= nil do
        if obj_has_model_extended(o, E_MODEL_MARIO) ~= 0 then
            if o.hookRender == 0 then o.hookRender = 1 end
            mario_goomba_chase(o)
        end
        o = obj_get_next_with_same_behavior_id(o)
    end
end)

hook_event(HOOK_ON_OBJECT_RENDER, function(o)
    if o == gMarioStates[0].marioObj then return restore_lean() end
    if obj_has_behavior_id(o, id_bhvGoomba) == 0 or obj_has_model_extended(o, E_MODEL_MARIO) == 0 then return end
    local a = o.header.gfx.animInfo
    if WALK ~= nil then
        clear_lean()
        smlua_anim_util_set_animation(o, "chaos_mario_walk")
        -- the Goomba restarts its own animation every frame, so we pick the frame ourselves (each one a bit
        -- out of step with the others)
        local frame = (get_global_timer() + (o.oSyncID % 7) * 11) % WALK.loopEnd
        a.animFrame, a.prevAnimFrame, a.animAccel = frame, (frame + WALK.loopEnd - 1) % WALK.loopEnd, 0
        a.animYTrans = 189   -- Mario's normal height scale; without it the body sits on the floor
        return
    end
    local mine = gMarioStates[0].marioObj.header.gfx.animInfo
    if mine.curAnim == nil then return end
    a.curAnim, a.animID = mine.curAnim, mine.animID
    a.animFrame, a.animAccel, a.animFrameAccelAssist = mine.animFrame, mine.animAccel, mine.animFrameAccelAssist
    a.animYTrans = mine.animYTrans
end)

C.register({
    id = "mario_goombas", name = "Mario Goombas", kind = "hinder", duration = 30, batch = 8, defaultRarity = 4,
    onMario = function(m, entry)
        if not is_local(m) or entry.spawned ~= nil then return end
        load_walk()
        spawn_around(m, entry, id_bhvGoomba, E_MODEL_MARIO, 4, 500, 50)
        play_sound(SOUND_OBJ_GOOMBA_ALERT, gGlobalSoundSource)
    end,
    onEnd = despawn_all,
})

-- Water Bomb Ambush: Bob-omb Battlefield's falling water bombs, in any level, dropping fast and often.
-- Each player's game drops its own (like Bomb Rain), aimed near or ahead of them, with a warning ring.
local WATER_HEIGHT, WATER_SPEED = 1500, 75
C.register({
    id = "water_bomb_ambush", name = "Water Bomb Ambush", kind = "hinder", duration = 15, scope = "world",
    group = "sky", batch = 8, defaultRarity = 4,
    onStart = function(entry) entry.tick = 0 end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        entry.tick = entry.tick + 1
        if entry.tick % 12 ~= 0 then return end
        local x, z = C.aim_drop(m, 700, WATER_HEIGHT, WATER_SPEED)
        local ground = find_floor_height(x, m.pos.y + 400, z)
        if ground < -10000 then return end
        C.add_warning(x, ground, z, 160, C.fall_frames(WATER_HEIGHT, WATER_SPEED))
        spawn_non_sync_object(id_bhvWaterBomb, E_MODEL_WATER_BOMB, x, ground + WATER_HEIGHT, z, function(o)
            o.oAction = 1          -- straight into "falling", skipping the slow start
            o.oMoveFlags = 0
            o.oVelY = -WATER_SPEED
        end)
    end,
})

------------------------------------------------------------------------------------------------ WORLD
-- Everything Follows You: enemies and other moving things slowly drift towards you
local followOn = false
hook_event(HOOK_UPDATE, function()
    if not followOn then return end
    local m = gMarioStates[0]
    for _, list in ipairs({ OBJ_LIST_PUSHABLE, OBJ_LIST_GENACTOR, OBJ_LIST_DESTRUCTIVE }) do
        local o = obj_get_first(list)
        while o ~= nil do
            if o.oHeldState == HELD_FREE and obj_has_behavior_id(o, id_bhvMario) == 0 and o ~= m.riddenObj then
                local dx, dz = m.pos.x - o.oPosX, m.pos.z - o.oPosZ
                local d = math.sqrt(dx * dx + dz * dz)
                if d > 150 and d < 4000 then
                    local nx, nz = o.oPosX + dx / d * 6, o.oPosZ + dz / d * 6
                    if find_floor_height(nx, o.oPosY + 100, nz) > -10000 then o.oPosX, o.oPosZ = nx, nz end
                end
            end
            o = obj_get_next(o)
        end
    end
end)

C.register({
    id = "everything_follows", name = "Everything Follows You", kind = "hinder", duration = 20, scope = "world",
    batch = 8, defaultRarity = 4,
    onStart = function() followOn = true end,
    onEnd = function() followOn = false end,
})

C.register({
    id = "random_text_boxes", name = "Random Text Boxes", kind = "hinder", duration = 25, scope = "world", batch = 8,
    defaultRarity = 4,
    onStart = function(entry) entry.tick = 0 end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        entry.tick = entry.tick + 1
        -- a random line from the game every 6 seconds, when no other text box is open
        if entry.tick % 180 == 30 and get_dialog_id() == -1 then
            create_dialog_box(math.random(0, 169))
        end
    end,
})

C.register({
    id = "random_colours", name = "Random Colours", kind = "hinder", duration = 20, scope = "world", batch = 8,
    defaultRarity = 4,
    onStart = function(entry) entry.tick = 0 end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        entry.tick = entry.tick + 1
        if entry.tick % 20 ~= 1 then return end
        for i = 0, MAX_PLAYERS - 1 do
            local np = gNetworkPlayers[i]
            if np.connected then
                for part = PANTS, EMBLEM do
                    network_player_set_override_palette_color(np, part,
                        { r = math.random(0, 255), g = math.random(0, 255), b = math.random(0, 255) })
                end
            end
        end
    end,
    onEnd = function()
        for i = 0, MAX_PLAYERS - 1 do network_player_reset_override_palette(gNetworkPlayers[i]) end
    end,
})

------------------------------------------------------------------------------------------------ HELP
C.register({
    id = "mega_long_jump", name = "Mega Long Jump", kind = "help", duration = 25, group = "jump", batch = 8,
    defaultRarity = 5,
    label = function() return "long jumps go much further" end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        if m.action == ACT_LONG_JUMP and entry.lastAction ~= ACT_LONG_JUMP then
            m.forwardVel = math.min(m.forwardVel * 1.8, 110)
            m.vel.y = m.vel.y * 1.3
            set_mario_particle_flags(m, PARTICLE_MIST_CIRCLE, 0)
        end
        entry.lastAction = m.action
    end,
})
