require("/constants")

local _abs  = math.abs
local _max  = math.max

local sFlutter = {}
for i = 0, MAX_PLAYERS - 1 do
    sFlutter[i] = { count = 0, cooldown = 0 }
end

local sDoorRideAction = {}

---@param m MarioState
local function yoshi_ride_flutter_update_vel(m)
    m.actionTimer = m.actionTimer + 1
    if m.actionTimer == 1 then
        m.vel.y = 15
    elseif m.actionTimer <= 45 then
        m.vel.y = 15 * 0.01 * m.actionTimer
        if m.vel.y < -3 then
            m.vel.y = -3
        end
    else
        local gravity = (45 - m.actionTimer)
        m.vel.y = 15 * 0.1 * gravity
    end
    air_fluttering(m, 0.6, 3.0, 2.0, 28.0)
end

---@param m MarioState
local function yoshi_dismount(m)
    if (m.controller.buttonPressed & Z_TRIG) == 0 then return false end
    m.input = m.input & ~INPUT_Z_PRESSED

    -- Z throws what Mario holds then shoots eggs then gets off Yoshi
    if m.heldObj ~= nil then
        mario_throw_held_object(m)
        return false
    end
    if yoshi_egg_try_shoot(m) then return false end
    yoshi_egg_clear(m)
    mario_stop_riding_object(m)
    m.pos.y = _max(m.pos.y, m.marioObj.header.gfx.pos.y)
    set_mario_action(m, ACT_TRIPLE_JUMP, 0)
    return true
end

---@param m MarioState
local function yoshi_lost(m)
    if m.playerIndex ~= 0 then return false end
    local o = m.riddenObj
    if o == nil or (o.activeFlags & ACTIVE_FLAG_DEACTIVATED) ~= 0 or obj_has_behavior_id(o, id_bhvRender96YoshiRideable) == 0 then
        m.riddenObj = nil
        yoshi_egg_clear(m)
        set_mario_action(m, ACT_FREEFALL, 0)
        return true
    end
    return false
end

---@param m MarioState
local function yoshi_walk_speed(m)
    local targetSpeed = (m.floor ~= nil and m.floor.type == SURFACE_SLOW) and 32.0 or 48.0
    if m.intendedMag < 24 then targetSpeed = m.intendedMag end
    if m.quicksandDepth > 10.0 then targetSpeed = targetSpeed * (6.25 / m.quicksandDepth) end

    if     m.forwardVel <= 0.0         then m.forwardVel = m.forwardVel + 1.1
    elseif m.forwardVel <= targetSpeed then m.forwardVel = m.forwardVel + (1.1 - m.forwardVel / targetSpeed)
    elseif m.floor ~= nil and m.floor.normal.y >= 0.95 then m.forwardVel = m.forwardVel - 1.0 end

    if m.forwardVel > 64.0 then m.forwardVel = 64.0 end

    m.faceAngle.y = m.intendedYaw - approach_s32(math.s16(m.intendedYaw - m.faceAngle.y), 0, 0x800, 0x800)
    apply_slope_accel(m)
end

---@param m MarioState
local function yoshi_land(m)
    local f = sFlutter[m.playerIndex]
    f.count = 0
    f.cooldown = 0
    return set_mario_action(m, ACT_R96_YOSHI_RIDE_WALK, 0)
end

---@param m MarioState
local function yoshi_check_flutter(m)
    local f = sFlutter[m.playerIndex]
    if f.cooldown > 0 then
        f.cooldown = f.cooldown - 1
        return false
    end
    if (m.input & INPUT_A_DOWN) == 0 or m.vel.y >= 0 or f.count >= 3 then return false end
    return set_mario_action(m, ACT_R96_YOSHI_RIDE_FLUTTER, 0)
end

-------------
-- Actions --
-------------

---@param m MarioState
local function act_yoshi_ride_idle(m)
    if yoshi_lost(m) or yoshi_dismount(m) then
        return 1
    end

    set_mario_animation(m, MARIO_ANIM_SLIDING_ON_BOTTOM_WITH_LIGHT_OBJ)
    smlua_anim_util_set_animation(m.marioObj, CHAR_ANIM_R96_MARIO_RIDING_YOSHI_IDLE)

    if stationary_ground_step(m) == GROUND_STEP_LEFT_GROUND then
        return set_mario_action(m, ACT_R96_YOSHI_RIDE_FALL, 0)
    end
    if (m.input & INPUT_A_PRESSED) ~= 0 then
        return set_mario_action(m, ACT_R96_YOSHI_RIDE_JUMP, 0)
    end
    if (m.input & INPUT_NONZERO_ANALOG) ~= 0 then
        m.faceAngle.y = m.intendedYaw
        return set_mario_action(m, ACT_R96_YOSHI_RIDE_WALK, 0)
    end
    mario_set_forward_vel(m, 0)
end

---@param m MarioState
local function act_yoshi_ride_walk(m)
    if yoshi_lost(m) or yoshi_dismount(m) then
        return 1
    end

    set_mario_animation(m, MARIO_ANIM_SLIDING_ON_BOTTOM_WITH_LIGHT_OBJ)
    smlua_anim_util_set_animation(m.marioObj, CHAR_ANIM_R96_MARIO_RIDING_YOSHI_RUN)
    yoshi_walk_speed(m)

    local step = perform_ground_step(m)
    if step == GROUND_STEP_LEFT_GROUND then
        return set_mario_action(m, ACT_R96_YOSHI_RIDE_FALL, 1)
    elseif step == GROUND_STEP_HIT_WALL then
        m.forwardVel = 6
        if (m.input & INPUT_ZERO_MOVEMENT) ~= 0 then
            return set_mario_action(m, ACT_R96_YOSHI_RIDE_IDLE, 0)
        end
    elseif step == GROUND_STEP_NONE then
        if m.intendedMag - m.forwardVel > 16.0 then
            m.particleFlags = m.particleFlags | PARTICLE_DUST
        end
    end

    if (m.input & INPUT_A_PRESSED) ~= 0 then return set_mario_action(m, ACT_R96_YOSHI_RIDE_JUMP, 0) end
    if _abs(m.forwardVel) <= 1 then return set_mario_action(m, ACT_R96_YOSHI_RIDE_IDLE, 0) end
    if (m.input & INPUT_NONZERO_ANALOG) ~= 0 and m.forwardVel <= 5 then mario_set_forward_vel(m, 5) end
end

---@param m MarioState
local function act_yoshi_ride_jump(m)
    if yoshi_lost(m) or yoshi_dismount(m) then
        return 1
    end

    if m.actionTimer == 0 then
        play_character_sound(m, CHAR_SOUND_YAH_WAH_HOO)
        m.vel.y = 47.0 + m.forwardVel * 0.25
    end
    if m.actionTimer > 0 and yoshi_check_flutter(m) then
        return 1
    end
    update_air_without_turn(m)
    if perform_air_step(m, 0) == AIR_STEP_LANDED then
        return yoshi_land(m)
    end

    set_mario_animation(m, MARIO_ANIM_SLIDING_ON_BOTTOM_WITH_LIGHT_OBJ)
    smlua_anim_util_set_animation(m.marioObj, CHAR_ANIM_R96_MARIO_RIDING_YOSHI_JUMP)
    m.actionTimer = m.actionTimer + 1
end

---@param m MarioState
local function act_yoshi_ride_flutter(m)
    if yoshi_lost(m) or yoshi_dismount(m) then
        return 1
    end

    local f = sFlutter[m.playerIndex]
    if m.actionTimer == 0 then
        f.count = f.count + 1
        m.vel.y = _max(m.vel.y, -10)
        play_sound(SOUND_GENERAL_YOSHI_TALK, m.marioObj.header.gfx.cameraToObject)
    end

    if (m.input & INPUT_A_DOWN) == 0 or m.vel.y < -10 then
        f.cooldown = 5
        return set_mario_action(m, ACT_R96_YOSHI_RIDE_FALL, 0)
    end

    yoshi_ride_flutter_update_vel(m)
    if m.actionTimer % 4 == 1 then
        m.particleFlags = m.particleFlags | PARTICLE_DUST
    end
    set_mario_animation(m, MARIO_ANIM_SLIDING_ON_BOTTOM_WITH_LIGHT_OBJ)
    smlua_anim_util_set_animation(m.marioObj, CHAR_ANIM_R96_MARIO_RIDING_YOSHI_RUN)
    if m.actionTimer % 4 == 0 then
        local info = m.marioObj.header.gfx.animInfo
        info.animFrame = info.animFrame - 1
    end
    if perform_air_step(m, 0) == AIR_STEP_LANDED then
        return yoshi_land(m)
    end
end

---@param m MarioState
local function act_yoshi_ride_fall(m)
    if yoshi_lost(m) or yoshi_dismount(m) then
        return 1
    end

    if m.actionTimer > 0 and yoshi_check_flutter(m) then
        return 1
    end

    update_air_without_turn(m)
    if perform_air_step(m, 0) == AIR_STEP_LANDED then
        return yoshi_land(m)
    end

    set_mario_animation(m, MARIO_ANIM_SLIDING_ON_BOTTOM_WITH_LIGHT_OBJ)
    smlua_anim_util_set_animation(m.marioObj, CHAR_ANIM_R96_MARIO_RIDING_YOSHI_FALL)
    m.actionTimer = m.actionTimer + 1
end

-----------
-- Hooks --
-----------

---@param m MarioState
local function yoshi_update(m)
    if YOSHI_RIDE_ACTIONS[m.action] then
        yoshi_set_anim_speed(m.marioObj, 0)
        if m.playerIndex == 0 and (m.input & INPUT_B_PRESSED) ~= 0 then
            yoshi_tongue_start(m)
        end
    end
    -- Keeps the riding pose during dialog
    if YOSHI_DIALOG_ACTIONS[m.action] and yoshi_get_ridden(m) ~= nil then
        set_mario_animation(m, MARIO_ANIM_SLIDING_ON_BOTTOM_WITH_LIGHT_OBJ)
        smlua_anim_util_set_animation(m.marioObj, CHAR_ANIM_R96_MARIO_RIDING_YOSHI_IDLE)
    end
end

---@param m MarioState
---@param interactType integer
local function yoshi_allow_interact(m, _, interactType)
    if YOSHI_RIDE_ACTIONS[m.action] and (interactType == INTERACT_POLE or interactType == INTERACT_KOOPA_SHELL) then
        return false
    end
    if (m.action == ACT_R96_YOSHI_RIDE_IDLE or m.action == ACT_R96_YOSHI_RIDE_WALK)
        and (interactType == INTERACT_DOOR or interactType == INTERACT_WARP_DOOR) then
        sDoorRideAction[m.playerIndex] = m.action
        m.action = ACT_WALKING
    end
end

---@param m MarioState
---@param interactType integer
---@param interacted boolean
local function yoshi_on_interact(m, _, interactType, interacted)
    local saved = sDoorRideAction[m.playerIndex]
    if saved == nil or (interactType ~= INTERACT_DOOR and interactType ~= INTERACT_WARP_DOOR) then return end
    sDoorRideAction[m.playerIndex] = nil
    if not interacted and m.action == ACT_WALKING then m.action = saved end
end

---@param m MarioState
---@param nextAct integer
local function yoshi_before_set_action(m, nextAct)
    local keep = function (a) return YOSHI_DOOR_ACTIONS[a] or YOSHI_DIALOG_ACTIONS[a] end
    if not keep(m.action) or keep(nextAct) then return end
    if m.riddenObj == nil or obj_has_behavior_id(m.riddenObj, id_bhvRender96YoshiRideable) == 0 then return end
    if nextAct == ACT_IDLE then return ACT_R96_YOSHI_RIDE_IDLE end
    if nextAct == ACT_WALKING then return ACT_R96_YOSHI_RIDE_WALK end
end

hook_event(HOOK_MARIO_UPDATE, yoshi_update)
hook_event(HOOK_ALLOW_INTERACT, yoshi_allow_interact)
hook_event(HOOK_ON_INTERACT, yoshi_on_interact)
hook_event(HOOK_BEFORE_SET_MARIO_ACTION, yoshi_before_set_action)

hook_mario_action(ACT_R96_YOSHI_RIDE_IDLE,    act_yoshi_ride_idle)
hook_mario_action(ACT_R96_YOSHI_RIDE_WALK,    act_yoshi_ride_walk)
hook_mario_action(ACT_R96_YOSHI_RIDE_JUMP,    act_yoshi_ride_jump)
hook_mario_action(ACT_R96_YOSHI_RIDE_FLUTTER, act_yoshi_ride_flutter)
hook_mario_action(ACT_R96_YOSHI_RIDE_FALL,    act_yoshi_ride_fall)
