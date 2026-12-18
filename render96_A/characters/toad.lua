local charSelect = require("/lib/char-select")
require("/constants")

local TOAD_CHARGE_FRAMES  = 30
local TOAD_ROLL_SPEED_MAX = 90

local sToads = {}
for i = 0, MAX_PLAYERS - 1 do
    sToads[i] = { airSpeed = 0, landFrames = 0, charge = 0 }
end

-------------
-- Actions --
-------------

---@param m MarioState
local function act_toad_roll(m)
    if m.actionTimer == 0 then
        m.forwardVel = math.min(math.max(m.forwardVel, 45), TOAD_ROLL_SPEED_MAX)
        play_sound(SOUND_ACTION_SPIN, m.marioObj.header.gfx.cameraToObject)
        play_character_sound(m, CHAR_SOUND_HOOHOO)
    end
    m.actionTimer = m.actionTimer + 1

    -- Tapping A speeds the roll up
    if (m.input & INPUT_A_PRESSED) ~= 0 then
        m.forwardVel = math.min(m.forwardVel + 8, TOAD_ROLL_SPEED_MAX)
        play_sound(SOUND_ACTION_SPIN, m.marioObj.header.gfx.cameraToObject)
    else
        m.forwardVel = approach_f32(m.forwardVel, 0, 0.8, 0.8)
    end
    if m.forwardVel < 12 then
        if (m.input & INPUT_Z_DOWN) ~= 0 then return set_mario_action(m, ACT_CROUCHING, 0) end
        return set_mario_action(m, ACT_DECELERATING, 0)
    end

    if (m.input & INPUT_NONZERO_ANALOG) ~= 0 then
        m.faceAngle.y = m.intendedYaw - approach_s32(math.s16(m.intendedYaw - m.faceAngle.y), 0, 0x400, 0x400)
    end
    mario_set_forward_vel(m, m.forwardVel)

    set_character_anim_with_accel(m, CHAR_ANIM_FORWARD_SPINNING, math.floor(0x10000 * m.forwardVel / 45))
    if is_anim_at_end(m) ~= 0 then set_anim_to_frame(m, 0) end

    local step = perform_ground_step(m)
    if step == GROUND_STEP_NONE then
        set_mario_particle_flags(m, PARTICLE_DUST, 0)
    elseif step == GROUND_STEP_LEFT_GROUND then
        set_mario_action(m, ACT_FREEFALL, 0)
    elseif step == GROUND_STEP_HIT_WALL then
        mario_set_forward_vel(m, -16)
        set_mario_action(m, ACT_GROUND_BONK, 0)
    end
    return false
end

-----------
-- Hooks --
-----------

---@param m MarioState
local function toad_update(m)
    local t = sToads[m.playerIndex]
    m.marioObj.hitboxHeight = 100

    if (m.action & ACT_FLAG_AIR) ~= 0 then
        t.airSpeed = m.forwardVel
        t.landFrames = 0
    else
        t.landFrames = t.landFrames + 1
    end

    if m.action == ACT_CROUCHING or m.action == ACT_START_CROUCHING then
        t.charge = math.min(t.charge + 1, TOAD_CHARGE_FRAMES)
        if t.charge == TOAD_CHARGE_FRAMES then set_mario_particle_flags(m, PARTICLE_SPARKLES, 0) end
    else
        t.charge = 0
    end
end

---@param m MarioState
local function toad_before_phys_step(m)
    if m.action == ACT_WALKING and m.forwardVel >= 29 then
        mario_set_forward_vel(m, 40)
    end
end

---@param m MarioState
---@param action integer
local function toad_before_set_action(m, action)
    if action == ACT_DOUBLE_JUMP or action == ACT_TRIPLE_JUMP then return ACT_JUMP end
    if action == ACT_LONG_JUMP then return ACT_R96_TOAD_ROLL end
    if action == ACT_BACKFLIP then
        local t = sToads[m.playerIndex]
        t.chargeJump = t.charge
        return ACT_DOUBLE_JUMP
    end
    -- B in the belly slide dives again faster
    if m.action == ACT_DIVE_SLIDE and (action == ACT_FORWARD_ROLLOUT or action == ACT_BACKWARD_ROLLOUT)
        and (m.input & INPUT_B_PRESSED) ~= 0 then
        sToads[m.playerIndex].slideSpeed = math.min(math.max(m.forwardVel, 0) + 12, TOAD_ROLL_SPEED_MAX)
        return ACT_DIVE
    end
end

---@param m MarioState
local function toad_on_set_action(m)
    local t = sToads[m.playerIndex]
    if m.action == ACT_JUMP then
        local speed = m.forwardVel / 0.8
        if t.landFrames <= 6 then speed = math.max(speed, t.airSpeed) end
        m.forwardVel = math.min(speed, 56)
    elseif m.action == ACT_DOUBLE_JUMP and t.chargeJump then
        m.vel.y = 40 + 35 * t.chargeJump / TOAD_CHARGE_FRAMES
        mario_set_forward_vel(m, 0)
        t.chargeJump = nil
    elseif m.action == ACT_DIVE and t.slideSpeed then
        mario_set_forward_vel(m, t.slideSpeed)
        m.vel.y = 12
        t.slideSpeed = nil
    elseif m.action == ACT_DIVE_SLIDE then
        mario_set_forward_vel(m, m.forwardVel * 1.25)
    end
end

---@param m MarioState
---@param o Object
---@param interactType integer
local function toad_allow_interact(m, o, interactType)
    if (interactType & (INTERACT_BOUNCE_TOP | INTERACT_BOUNCE_TOP2 | INTERACT_KOOPA)) == 0 then return end
    if (determine_interaction(m, o) & INT_HIT_FROM_ABOVE) == 0 then return end
    m.vel.y = 25
    return false
end

hook_event(HOOK_ON_MODS_LOADED, function ()
    charSelect.character_set_locked(CT_TOAD, is_toad_unlocked, true, "\\#f44\\Toad\\#\\")
    charSelect.character_hook_moveset(CT_TOAD, HOOK_MARIO_UPDATE, toad_update)
    charSelect.character_hook_moveset(CT_TOAD, HOOK_BEFORE_PHYS_STEP, toad_before_phys_step)
    charSelect.character_hook_moveset(CT_TOAD, HOOK_BEFORE_SET_MARIO_ACTION, toad_before_set_action)
    charSelect.character_hook_moveset(CT_TOAD, HOOK_ON_SET_MARIO_ACTION, toad_on_set_action)
    charSelect.character_hook_moveset(CT_TOAD, HOOK_ALLOW_INTERACT, toad_allow_interact)
end)

hook_mario_action(ACT_R96_TOAD_ROLL, act_toad_roll)
