-- name: Got Milk? Powerup
-- description: Adds a Milk Powerup

local r96lib = require("/lib/r96lib")
require("/constants")

local MILK_NORMAL = 1
local MILK_BIG = 5

local MILK_IMMUNE = INTERACT_FLAME | INTERACT_SHOCK | INTERACT_TEXT | INTERACT_GRABBABLE | INTERACT_CAP | INTERACT_KOOPA
    | INTERACT_STRONG_WIND | INTERACT_WARP_DOOR | INTERACT_KOOPA_SHELL | INTERACT_DAMAGE
local MILK_JUMPS = T({ ACT_JUMP, ACT_DOUBLE_JUMP, ACT_TRIPLE_JUMP, ACT_SPECIAL_TRIPLE_JUMP, ACT_FLYING_TRIPLE_JUMP, ACT_LONG_JUMP,
    ACT_BACKFLIP, ACT_SIDE_FLIP, ACT_WALL_KICK_AIR, ACT_HOLD_JUMP, ACT_STEEP_JUMP, ACT_TOP_OF_POLE_JUMP, ACT_RIDING_SHELL_JUMP,
    ACT_R96_LUIGI_BACKFLIP, ACT_R96_WARIO_TRIPLE_JUMP, ACT_R96_WARIO_HOLD_JUMP, ACT_R96_WARIO_HOLD_HEAVY_JUMP,
    ACT_R96_BANANAMAN_JUMP, ACT_R96_YOSHI_RIDE_JUMP })
local MILK_LANDINGS = T({ ACT_FREEFALL_LAND, ACT_JUMP_LAND, ACT_DOUBLE_JUMP_LAND, ACT_TRIPLE_JUMP_LAND, ACT_LONG_JUMP_LAND, ACT_BACKFLIP_LAND })

for i = 0, MAX_PLAYERS - 1 do
    gPlayerSyncTable[i].milkSize = MILK_NORMAL
end

local audioStream = nil
local milkFrame = 1
local milkTimer = 0
local walkTimer = 0
local milkGrowShrink = { 1, 0, 1, 0, 1, 0, 1, 0 }
local sScaled = {}
local sJumpBoosted = {}

local function is_milk(m)
    return gPlayerSyncTable[m.playerIndex].milkSize == MILK_BIG
end

local function mario_growth(grow, shrink)
    local s = gPlayerSyncTable[0]
    milkTimer = milkTimer + 1
    if milkTimer % 10 == 0 and milkFrame ~= 9 then
        if milkGrowShrink[milkFrame] == 0 then s.milkSize = s.milkSize - shrink end
        if milkGrowShrink[milkFrame] == 1 then s.milkSize = s.milkSize + grow end
        milkFrame = milkFrame + 1
    end
end

local function milk_stop()
    walkTimer = 0
    milkTimer = 0
    milkFrame = 1
    gPlayerSyncTable[0].milkSize = MILK_NORMAL
    audio_stream_stop(AUDIO_R96_GOT_MILK_POWERUP)
    if audioStream ~= nil then
        audio_stream_set_looping(audioStream, false)
        audio_stream_stop(audioStream)
        audioStream = nil
        stop_cap_music()
    end
end

local function milk_explode(o, isEnemy)
    spawn_non_sync_object(id_bhvExplosion, E_MODEL_EXPLOSION, o.oPosX, o.oPosY, o.oPosZ, nil)
    if isEnemy then
        spawn_sync_object(id_bhvMrIBlueCoin, E_MODEL_BLUE_COIN, o.oPosX, o.oPosY, o.oPosZ, nil)
    end
    obj_mark_for_deletion(o)
    if o.oSyncID ~= 0 then network_send_object(o, true) end
end

local function milk_stomp(m, shake)
    set_camera_shake_from_point(shake, m.pos.x, m.pos.y, m.pos.z)
    play_sound(SOUND_OBJ_POUNDING_LOUD, m.marioObj.header.gfx.cameraToObject)
end

--- @param m MarioState
local function act_milk_grab(m)
    set_mario_animation(m, MARIO_ANIM_A_POSE)
    r96lib.play_anim(m.marioObj, CHAR_ANIM_R96_MARIO_GOT_MILK)
    stop_and_set_height_to_floor(m)
    if m.playerIndex ~= 0 then return end
    local frame = m.marioObj.header.gfx.animInfo.animFrame
    local skip = m.controller.buttonPressed & (A_BUTTON | B_BUTTON) ~= 0 or m.pos.y < m.waterLevel
    if skip and frame < 580 then
        set_anim_to_frame(m, 580)
    end
    if frame >= 596 and m.heldObj == nil then
        mario_grab_used_object(m)
        m.marioBodyState.grabPos = GRAB_POS_LIGHT_OBJ
    end
    if is_anim_at_end(m) == 1 then
        audio_stream_play(AUDIO_R96_GOT_MILK_POWERUP, true, 2)
        return set_mario_action(m, ACT_R96_MILK_GROW, 0)
    end
end

-- Camera shots per anim frame
local MILK_SHOTS = {
    { 0, { 235, 114, 339, -9, 59, 250 } },
    { 92, { 73, 87, 358, 28, 84, 410 }, 169, { 93, 85, 243, 29, 47, 608 } },
    { 169, { 61, 79, 789, 29, 47, 608 } },
    { 202, { 27, 455, 152, 27, 545, -40 } },
    { 215, { 129, 525, -13, 27, 534, -40 }, 251, { 90, 131, 198, 27, 25, 25 } },
    { 251, { -82, 66, 134, 27, 25, 25 }, 419, { -157, 112, -115, 2, 57, 14 } },
    { 419, { 57, 121, 270, 12, 66, 14 } },
    { 445, { 12, 88, -144, 12, 66, 14 } },
    { 490, { 125, 80, -9, -19, 54, 15 } },
}

local sMilkCam = false

local function milk_camera()
    local m = gMarioStates[0]
    if m.action ~= ACT_R96_MILK_GRAB then
        if sMilkCam then
            sMilkCam = false
            camera_unfreeze()
            audio_stream_stop(AUDIO_R96_GOT_MILK_CUTSCENE)
            fade_volume_scale(SEQ_PLAYER_LEVEL, 127, 1)
        end
        return
    end
    if smlua_anim_util_get_current_animation_name(m.marioObj) ~= CHAR_ANIM_R96_MARIO_GOT_MILK then return end
    if not sMilkCam then
        sMilkCam = true
        camera_freeze()
        audio_stream_set_looping(AUDIO_R96_GOT_MILK_CUTSCENE, true)
        audio_stream_play(AUDIO_R96_GOT_MILK_CUTSCENE, true, 1.5)
        fade_volume_scale(SEQ_PLAYER_LEVEL, 0, 1)
    end

    local frame = m.marioObj.header.gfx.animInfo.animFrame
    local shot = MILK_SHOTS[1]
    for _, s in ipairs(MILK_SHOTS) do
        if frame >= s[1] then shot = s end
    end
    local a, b = shot[2], shot[4] or shot[2]
    local t = shot[3] and math.min((frame - shot[1]) / (shot[3] - shot[1]), 1) or 0
    local function at(i) return a[i] + (b[i] - a[i]) * t end
    local fx, fy, fz = m.pos.x + at(4), m.pos.y + at(5), m.pos.z + at(6)
    vec3f_set(gLakituState.pos, fx + (at(1) - at(4)) * 3, fy + (at(2) - at(5)) * 3, fz + (at(3) - at(6)) * 3)
    vec3f_set(gLakituState.focus, fx, fy, fz)
end

--- @param m MarioState
local function act_milk_grow(m)
    if m.playerIndex ~= 0 then return end
    mario_growth(1.5, 0.5)
    if milkFrame == 9 then
        audio_stream_stop(AUDIO_R96_GOT_MILK_POWERUP)
        walkTimer = 0
        milkTimer = 0
        milkFrame = 1
        gPlayerSyncTable[0].milkSize = MILK_BIG
        audioStream = AUDIO_R96_GOT_MILK_SONG
        audio_stream_set_loop_points(audioStream, 0, 333353)
        audio_stream_set_looping(audioStream, true)
        audio_stream_play(audioStream, true, 2)
        play_cap_music(0)
        return set_mario_action(m, ACT_IDLE, 0)
    end
end

--- @param m MarioState
local function act_milk_shrink(m)
    if m.playerIndex ~= 0 then return end
    mario_growth(0.5, 1.5)
    if milkFrame == 9 then
        milk_stop()
        return set_mario_action(m, ACT_IDLE, 0)
    end
end

--- @param m MarioState
local function mario_update(m)
    local size = gPlayerSyncTable[m.playerIndex].milkSize
    local marioObj = m.marioObj

    if not MILK_JUMPS[m.action] then sJumpBoosted[m.playerIndex] = nil end

    if size ~= MILK_NORMAL then
        vec3f_set(marioObj.header.gfx.scale, size, size, size)
        marioObj.hitboxRadius = 37 * size
        marioObj.hitboxHeight = marioObj.hitboxHeight * size
        sScaled[m.playerIndex] = true
    elseif sScaled[m.playerIndex] then
        marioObj.hitboxRadius = 37
        sScaled[m.playerIndex] = nil
    end

    if size == MILK_BIG then
        if m.action & ACT_FLAG_SWIMMING ~= 0 then marioObj.header.gfx.pos.y = marioObj.header.gfx.pos.y - 260 end
        spawn_non_sync_object(id_bhvCoinSparkles, E_MODEL_SPARKLES_ANIMATION,
            m.pos.x + math.random(-70, 70) * size, m.pos.y + math.random(-40, 100) * size, m.pos.z + math.random(-70, 70) * size,
            function(o) obj_scale(o, 0.5 * size) end)
    end

    if m.playerIndex == 0 and size ~= MILK_NORMAL then
        m.peakHeight = m.pos.y

        local group = m.action & ACT_GROUP_MASK
        if group ~= ACT_GROUP_AUTOMATIC and group ~= ACT_GROUP_CUTSCENE then
            resolve_and_return_wall_collisions(m.pos, 30 * size, 24 * size)
            resolve_and_return_wall_collisions(m.pos, 60 * size, 50 * size)
            marioObj.header.gfx.pos.x = m.pos.x
            marioObj.header.gfx.pos.z = m.pos.z
        end

        local spitter = obj_get_nearest_object_with_behavior_id(marioObj, id_bhvFireSpitter)
        if size == MILK_BIG and spitter and dist_between_objects(marioObj, spitter) < marioObj.hitboxRadius + 100 then
            milk_explode(spitter, true)
        end
    end

    if m.playerIndex ~= 0 or audioStream == nil or m.action == ACT_R96_MILK_SHRINK then return end

    walkTimer = walkTimer + 1
    local framesLeft = 900 - walkTimer
    if framesLeft < 90 then
        audio_stream_set_volume(audioStream, 2 * math.max(framesLeft, 0) / 90)
    end
    if framesLeft <= 0 and m.action & ACT_FLAG_INTANGIBLE == 0 then
        set_mario_action(m, ACT_R96_MILK_SHRINK, 0)
    end
end

--- @param m MarioState
local function before_mario_update(m)
    if sScaled[m.playerIndex] then
        m.marioObj.hitboxHeight = m.action & ACT_FLAG_SHORT_HITBOX ~= 0 and 100 or 160
    end
end

--- @param m MarioState
local function before_phys_step(m, stepType)
    if not is_milk(m) then return end
    if stepType == STEP_TYPE_GROUND and m.action == ACT_WALKING then
        m.vel.x = m.vel.x * 2
        m.vel.z = m.vel.z * 2
    elseif MILK_JUMPS[m.action] and sJumpBoosted[m.playerIndex] ~= m.action and m.vel.y > 0 then
        m.vel.y = m.vel.y * math.sqrt(1.5)
        sJumpBoosted[m.playerIndex] = m.action
    end
end

--- @param m MarioState
local function before_set_mario_action(m, action)
    if is_milk(m) and (action == ACT_PUNCHING or action == ACT_MOVE_PUNCHING) then
        return ACT_GROUND_POUND
    end
end

--- @param m MarioState
local function on_set_mario_action(m)
    if not is_milk(m) then return end
    if m.action == ACT_GROUND_POUND_LAND then
        milk_stomp(m, SHAKE_POS_LARGE)
    elseif MILK_LANDINGS[m.action] then
        milk_stomp(m, SHAKE_POS_MEDIUM)
    end
end

--- @param m MarioState
--- @param o Object
local function allow_interact(m, o, interactType)
    if m.action == ACT_R96_MILK_GRAB then return false end
    if not is_milk(m) then return end
    if interactType & INTERACT_STAR_OR_KEY ~= 0 then
        if m.playerIndex == 0 then milk_stop() end
        return
    end
    local enemy = obj_is_attackable(o) or obj_is_bully(o) or obj_has_behavior_id(o, id_bhvBobomb) ~= 0
        or (obj_is_grabbable(o) and o.oInteractionSubtype & INT_SUBTYPE_GRABS_MARIO ~= 0)
    local sign = obj_has_behavior_id(o, id_bhvMessagePanel) ~= 0 or obj_has_behavior_id(o, id_bhvSignOnWall) ~= 0
    if (enemy or sign) and obj_has_behavior_id(o, id_bhvExplosion) == 0 then
        milk_explode(o, enemy)
        return false
    end
    if interactType & MILK_IMMUNE ~= 0 then return false end
end

local function on_play_sound(soundBits, pos)
    if soundBits & ~(0x7 << 16) ~= SOUND_ACTION_TERRAIN_STEP then return end
    for i = 0, MAX_PLAYERS - 1 do
        local m = gMarioStates[i]
        local c = m.marioObj and m.marioObj.header.gfx.cameraToObject
        if c and is_milk(m) and c.x == pos.x and c.y == pos.y and c.z == pos.z then
            return SOUND_OBJ_BOWSER_WALK
        end
    end
end

-----------------
-- Milk bottle --
-----------------

--- @param o Object
local function bhv_milk_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    o.hitboxRadius = 80
    o.hitboxHeight = 80
    o.oGraphYOffset = 30
    cur_obj_scale(0.5)
    if not has_toad_flag(TOAD_FLAG_BOWSER) then obj_mark_for_deletion(o) end
end

--- @param o Object
local function bhv_milk_loop(o)
    local m = gMarioStates[0]
    if o.oAction == 1 then
        if m.action ~= ACT_R96_MILK_GRAB then
            if m.heldObj == o then m.heldObj = nil end
            obj_mark_for_deletion(o)
        elseif o.oHeldState == HELD_HELD then
            cur_obj_hide()
        end
        return
    end

    o.oFaceAngleYaw = o.oFaceAngleYaw + 0x400
    spawn_non_sync_object(id_bhvSparkleSpawn, E_MODEL_NONE, o.oPosX, o.oPosY + 10, o.oPosZ, nil)

    -- Can't be grabbed underwater
    if m.action & ACT_FLAG_INTANGIBLE == 0 and m.action & ACT_GROUP_MASK ~= ACT_GROUP_SUBMERGED
        and obj_check_hitbox_overlap(m.marioObj, o) then
        play_sound(SOUND_MENU_EXIT_PIPE, m.marioObj.header.gfx.cameraToObject)
        if m.heldObj then mario_drop_held_object(m) end
        set_mario_action(m, ACT_R96_MILK_GRAB, 0)
        if m.action ~= ACT_R96_MILK_GRAB then return end
        m.pos.x, m.pos.z = -736, -3261
        m.faceAngle.y = -9414
        m.usedObj = o
        o.oFlags = o.oFlags | OBJ_FLAG_HOLDABLE
        o.oInteractType = INTERACT_GRABBABLE
        o.oPosX, o.oPosZ = -800, -3244
        o.oPosY = find_floor_height(-800, o.oPosY + 100, -3244)
        o.oGraphYOffset = 0
        o.oAction = 1
    end
end

id_bhvRender96Milk = r96lib.hook_behavior(nil, false, bhv_milk_init, bhv_milk_loop, OBJ_LIST_LEVEL, "Milk")

hook_mario_action(ACT_R96_MILK_GRAB, act_milk_grab)
hook_mario_action(ACT_R96_MILK_GROW, act_milk_grow)
hook_mario_action(ACT_R96_MILK_SHRINK, act_milk_shrink)

hook_event(HOOK_UPDATE, milk_camera)
hook_event(HOOK_BEFORE_MARIO_UPDATE, before_mario_update)
hook_event(HOOK_MARIO_UPDATE, mario_update)
hook_event(HOOK_BEFORE_PHYS_STEP, before_phys_step)
hook_event(HOOK_ON_PLAY_SOUND, on_play_sound)
hook_event(HOOK_BEFORE_SET_MARIO_ACTION, before_set_mario_action)
hook_event(HOOK_ON_SET_MARIO_ACTION, on_set_mario_action)
hook_event(HOOK_ALLOW_INTERACT, allow_interact)
hook_event(HOOK_ALLOW_HAZARD_SURFACE, function(m) if m.action == ACT_R96_MILK_GRAB then return false end end)
hook_event(HOOK_ON_LEVEL_INIT, milk_stop)
