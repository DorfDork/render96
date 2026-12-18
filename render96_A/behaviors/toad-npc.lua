local r96lib = require("/lib/r96lib")
local charSelect = require("/lib/char-select")
local bloWarps = require("/lib/warps")
require("/constants")

------------------------
-- Behavior functions --
------------------------

-- hat, vest
local TOAD_OUTFITS = {
    [DIALOG_133] = { 0, 3 }, -- castle inside first toad
    [DIALOG_135] = { 0, 3 }, -- WF room
    [DIALOG_134] = { 3, 2 }, -- JRB room
    [DIALOG_137] = { 1, 0 }, -- castle inside second floor next to bobomb painting
    [DIALOG_083] = { 4, 4 }, -- castle inside third floor star
    [DIALOG_076] = { 4, 4 }, -- castle inside second floor star
    [DIALOG_136] = { 2, 1 }, -- basement green wall toad
    [DIALOG_082] = { 4, 4 }, -- basement star
}

---@param dialogId DialogId
local function get_toad_outfit(dialogId)
    local outfit = TOAD_OUTFITS[dialogId]
    if outfit then return outfit end

    local dialogs = gBehaviorValues.dialogs
    if dialogId == dialogs.ToadStar1Dialog      then return TOAD_OUTFITS[DIALOG_082] end
    if dialogId == dialogs.ToadStar1AfterDialog then return TOAD_OUTFITS[DIALOG_082] end
    if dialogId == dialogs.ToadStar2Dialog      then return TOAD_OUTFITS[DIALOG_076] end
    if dialogId == dialogs.ToadStar2AfterDialog then return TOAD_OUTFITS[DIALOG_076] end
    if dialogId == dialogs.ToadStar3Dialog      then return TOAD_OUTFITS[DIALOG_083] end
    if dialogId == dialogs.ToadStar3AfterDialog then return TOAD_OUTFITS[DIALOG_083] end
end

-------------------------
-- Inner Workings Toad --
-------------------------

TOAD_INNER_WORKINGS = 1

local VANILLA_MODELS = {
    [CT_MARIO]   = E_MODEL_MARIO,
    [CT_LUIGI]   = E_MODEL_LUIGI,
    [CT_TOAD]    = E_MODEL_TOAD_PLAYER,
    [CT_WALUIGI] = E_MODEL_WALUIGI,
    [CT_WARIO]   = E_MODEL_WARIO,
}

local function toad_dialog(lines, choice)
    return { id = smlua_text_utils_allocate_dialog(), lines = lines, choice = choice }
end

local TOAD_DIALOG_INTRO = toad_dialog({
    "Whoa, you startled me! It's good to see another face down here.",
    "Bowser's been locking everybody away--Peach, the Toads, and even a few mustached plumbers!",
    "He's sealed your friends here inside these pipes, to make sure no one can ever stop him.",
    "Please, [CHARACTER], you have to find a way to free your friends, and put a stop to Bowser's plans!",
})

local TOAD_DIALOG_TIP = toad_dialog({
    "Having a tough time unlocking these pipes? Here's a tip from me:",
    "Check around every level for the most super-secret spots.",
    "You could find a clue anywhere, from inside a breakable box, to chucked into lethal lava!",
    "There's 8 keys to find for the green pipe, and 6 Golden Coins for the yellow pipe.",
    "Bowser did his best to hide them... But if anyone can find them, it's you, [CHARACTER]!",
})

local TOAD_DIALOG_LUIGI = toad_dialog({
    "Luigi! I just knew Mario would be able to break you out!",
    "With your Flutter Jumps and Backtwirls, I'm sure you'll be able to beat Bowser in no time.",
    "It's been a while since you've wandered the castle halls,",
    "so feel free to practice some of your moves to get yourself back in fighting shape.",
    "We believe in you, Luigi!",
})

local TOAD_DIALOG_WARIO = toad_dialog({
    "Wario! Boy, is it good that you're back in action!",
    "With your Shoulder Bash, Piledriver and Wild Swing moves, Bowser doesn't stand a chance!",
    "You've been locked up for quite a while, so make sure you try out your moves on some",
    "baddies to get yourself back in business.",
    "We're all rooting for you, Wario!",
})

local TOAD_DIALOG_MENU = toad_dialog({
    "Hey, what would you like to talk about?",
}, "//Tips//////Swap")

local TOAD_DIALOG_ASK = toad_dialog({
    "Thank you, [CHARACTER]! Now that the Power Stars are restored, us Toads can finally roam free!",
    "I've wanted to help you all fight Bowser and his army, but I've been stuck down here--",
})

local TOAD_DIALOG_CHOICE = toad_dialog({
    "Please, can I come with you, to keep the castle safe?",
}, "//Yes//////No")

local TOAD_DIALOG_YES = toad_dialog({
    "Oh, thank you, [CHARACTER]! You won't regret this!",
})

local TOAD_DIALOG_NO = toad_dialog({
    "I understand, you've had a long adventure. Take some time to rest.",
    "When you're ready to beat Bowser again, I'll be waiting right here!",
})

local sTalkDialogId = nil
local sQueue = {}
local sCurrent = nil
local sTalking = false
local sResponse = 0
local sMenuOpening = false
local sJoinPending = false
local sSwapArmed = false
local sPartnerChar = mod_storage_load_number("toad_partner")
local sPartnerAlt = math.max(mod_storage_load_number("toad_partner_alt"), 1)

local function cs_costume(charNum, alt)
    local chars = charSelect.character_get_full_table and charSelect.character_get_full_table()
    return chars and chars[charNum] and chars[charNum][alt]
end

local function player_costume()
    return charSelect.character_get_current_costume and charSelect.character_get_current_costume() or 1
end

local function player_name()
    local costume = cs_costume(charSelect.character_get_current_number(), player_costume())
    return costume and costume.name or gMarioStates[0].character.name
end

local function partner_model()
    local costume = cs_costume(sPartnerChar, sPartnerAlt)
    return costume and costume.model or VANILLA_MODELS[sPartnerChar] or E_MODEL_MARIO
end

---@param text string
local function toad_wrap(text)
    local lines = {}
    local line = nil
    for word in text:gmatch("%S+") do
        if line == nil then
            line = word
        elseif #line + 1 + #word <= 24 then
            line = line .. " " .. word
        else
            table.insert(lines, line)
            line = word
        end
    end
    if line ~= nil then
        table.insert(lines, line)
    end
    return lines
end

---@param dialog table
---@param name string
local function toad_dialog_set(dialog, name)
    if dialog.name == name then return end
    dialog.name = name

    local lines = {}
    for _, text in ipairs(dialog.lines) do
        for _, line in ipairs(toad_wrap((text:gsub("%[CHARACTER%]", name)))) do
            table.insert(lines, line)
        end
    end
    local linesPerBox = 4
    if dialog.choice then
        table.insert(lines, "")
        table.insert(lines, dialog.choice)
        linesPerBox = #lines
    end
    smlua_text_utils_dialog_replace(dialog.id, 1, linesPerBox, 30, 200, table.concat(lines, "\n"))
end

local function toad_pick_dialog()
    local charNum = charSelect.character_get_current_number()
    if has_toad_flag(TOAD_FLAG_BOWSER) then return TOAD_DIALOG_MENU end
    if charNum == CT_LUIGI then return TOAD_DIALOG_LUIGI end
    if charNum == CT_WARIO then return TOAD_DIALOG_WARIO end
    if not has_toad_flag(TOAD_FLAG_MET) then return TOAD_DIALOG_INTRO end
    return TOAD_DIALOG_TIP
end

local function toad_is_away()
    return has_toad_flag(TOAD_FLAG_JOINED) and charSelect.character_get_current_number() == CT_TOAD
end

-- Swaps places with Toad
local function toad_swap_start()
    sSwapArmed = false
    bloWarps.warp_in_place(function (m)
        if sJoinPending then
            set_toad_flag(TOAD_FLAG_JOINED)
            sJoinPending = false
        end
        local charNum = charSelect.character_get_current_number()
        if charNum == CT_TOAD then
            charSelect.character_set_current_number(sPartnerChar, sPartnerAlt)
        else
            sPartnerChar, sPartnerAlt = charNum, player_costume()
            mod_storage_save_number("toad_partner", sPartnerChar)
            mod_storage_save_number("toad_partner_alt", sPartnerAlt)
            charSelect.character_set_current_number(CT_TOAD, 1)
        end
        set_mario_action(m, ACT_IDLE, 0)
    end)
end

---@param dialog table
---@param after function?
local function toad_queue(dialog, after)
    table.insert(sQueue, { dialog = dialog, after = after })
end

local function toad_ask_answer(response)
    sJoinPending = response == 1
    toad_queue(sJoinPending and TOAD_DIALOG_YES or TOAD_DIALOG_NO)
end

local function toad_talk_update()
    if get_dialog_id() ~= DIALOG_NONE then
        if get_dialog_response() ~= 0 then sResponse = get_dialog_response() end
        return
    end

    if sCurrent ~= nil then
        local after = sCurrent.after
        sCurrent = nil
        if after ~= nil then after(sResponse) end
    end

    local m = gMarioStates[0]
    if #sQueue > 0 then
        if not sTalking then
            sTalking = true
            set_mario_action(m, ACT_WAITING_FOR_DIALOG, 0)
            set_time_stop_flags(TIME_STOP_ENABLED)
        end
        sCurrent = table.remove(sQueue, 1)
        sResponse = 0
        toad_dialog_set(sCurrent.dialog, player_name())
        if sCurrent.dialog.choice then
            create_dialog_box_with_response(sCurrent.dialog.id)
        else
            create_dialog_box(sCurrent.dialog.id)
        end
    elseif sTalking then
        sTalking = false
        clear_time_stop_flags(TIME_STOP_ENABLED)
        set_mario_action(m, ACT_IDLE, 0)
        if sJoinPending then toad_swap_start() end
    end
end

---@param dialogId integer
local function toad_on_dialog(dialogId)
    if dialogId ~= TOAD_DIALOG_MENU.id or sMenuOpening then return end
    sMenuOpening = true
    sResponse = 0
    create_dialog_box_with_response(dialogId)
    sMenuOpening = false
    return false
end

---@param o Object
local function toad_inner_workings_loop(o)
    if toad_is_away() then
        o.header.gfx.node.flags = o.header.gfx.node.flags | GRAPH_RENDER_INVISIBLE
        o.oIntangibleTimer = -1
        o.oInteractionSubtype = 0
        if obj_get_first_with_behavior_id(id_bhvRender96Sleeper) == nil then
            spawn_non_sync_object(id_bhvRender96Sleeper, partner_model(), o.oPosX, o.oPosY, o.oPosZ, function (sleeper)
                sleeper.oFaceAngleYaw = -0x1800
                sleeper.oMoveAngleYaw = -0x1800
            end)
        end
        return
    end
    o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_INVISIBLE
    o.oIntangibleTimer = 0

    if o.oToadMessageState == 4 then
        sTalkDialogId = sTalkDialogId or o.oToadMessageDialogId
        return
    end

    if sTalkDialogId == TOAD_DIALOG_INTRO.id then set_toad_flag(TOAD_FLAG_MET) end
    if sTalkDialogId == TOAD_DIALOG_MENU.id then
        if sResponse ~= 2 then
            toad_queue(TOAD_DIALOG_TIP)
        elseif has_toad_flag(TOAD_FLAG_JOINED) then
            toad_swap_start()
        else
            toad_queue(TOAD_DIALOG_ASK)
            toad_queue(TOAD_DIALOG_CHOICE, toad_ask_answer)
        end
    end
    sTalkDialogId = nil

    local dialog = toad_pick_dialog()
    toad_dialog_set(dialog, player_name())
    o.oToadMessageDialogId = dialog.id
end

---@param o Object
local function bhv_sleeper_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    local anim = o.header.gfx.animInfo
    anim.curAnim = get_mario_vanilla_animation(MARIO_ANIM_SLEEP_LYING)
    anim.animYTrans = 0xBD
    anim.animFrame = 0
    o.hookRender = 1
end

---@param o Object
local function bhv_sleeper_loop(o)
    if not toad_is_away() then
        obj_mark_for_deletion(o)
        return
    end
    local model = partner_model()
    if obj_has_model_extended(o, model) == 0 then obj_set_model_extended(o, model) end

    local m = gMarioStates[0]
    local dist = dist_between_objects(o, m.marioObj)
    if dist > 300 then
        sSwapArmed = true
    elseif sSwapArmed and dist < 200 and (m.action & (ACT_FLAG_STATIONARY | ACT_FLAG_MOVING)) ~= 0 then
        toad_swap_start()
    end
end

local SLEEPER_BODY_VECS = { "headAngle", "torsoAngle", "headPos", "torsoPos" }
local sBodySaved = nil

---@param o Object
local function toad_sleeper_render(o)
    if obj_has_behavior_id(o, id_bhvRender96Sleeper) == 0 or sBodySaved ~= nil then return end
    local bs = gMarioStates[0].marioBodyState
    sBodySaved = { action = bs.action, allowPartRotation = bs.allowPartRotation, punchState = bs.punchState }
    for _, k in ipairs(SLEEPER_BODY_VECS) do sBodySaved[k] = { x = bs[k].x, y = bs[k].y, z = bs[k].z } end
    bs.action = ACT_SLEEPING
    bs.allowPartRotation = 0
    bs.punchState = 0
    vec3s_zero(bs.headAngle)
    vec3s_zero(bs.torsoAngle)
end

local function toad_sleeper_render_done()
    if sBodySaved == nil then return end
    local bs = gMarioStates[0].marioBodyState
    bs.action, bs.allowPartRotation, bs.punchState = sBodySaved.action, sBodySaved.allowPartRotation, sBodySaved.punchState
    for _, k in ipairs(SLEEPER_BODY_VECS) do bs[k].x, bs[k].y, bs[k].z = sBodySaved[k].x, sBodySaved[k].y, sBodySaved[k].z end
    sBodySaved = nil
end

---@param m MarioState
local function toad_bowser_beaten(m)
    if m.playerIndex == 0 and m.action == ACT_JUMBO_STAR_CUTSCENE then set_toad_flag(TOAD_FLAG_BOWSER) end
end

---@param o Object
local function toad_squish_update(o)
    if o.oToadSquishTimer <= 0 then return end
    r96lib.squish_apply(o, o.oToadSquishTimer, 6, 0.25, -0.35, 0.25)
    o.oToadSquishTimer = (o.oToadSquishTimer + 1) % 7
end

---@param m MarioState
---@param o Object
local function toad_allow_interact(m, o)
    if obj_has_behavior_id(o, id_bhvRender96ToadMessage) == 0 then return end
    if determine_interaction(m, o) ~= INT_HIT_FROM_ABOVE then return end
    if o.oToadSquishTimer <= 0 then
        o.oToadSquishTimer = 1
        spawn_non_sync_object(id_bhvHorStarParticleSpawner, E_MODEL_NONE, m.pos.x, m.pos.y, m.pos.z, nil)
    end
    mario_bounce_off_object(m, o, 30)
    return false
end

---@param o Object
local function bhv_toad_render96_loop(o)
    toad_squish_update(o)
    if o.oBehParams2ndByte == TOAD_INNER_WORKINGS then
        toad_inner_workings_loop(o)
        return
    end

    local dialogId = (o.oBehParams >> 24) & 0xFF

    local outfit = get_toad_outfit(dialogId)
    if outfit then
        o.oSwitchState1 = outfit[1]
        o.oSwitchState2 = outfit[2]
    end
end

id_bhvRender96ToadMessage = r96lib.hook_behavior(id_bhvToadMessage, false, nil, bhv_toad_render96_loop)

-- The right Toad in the ending is red
---@param o Object
local function bhv_end_toad_render96_loop(o)
    if o.oPosX >= 0 then
        o.oSwitchState1 = 0
        o.oSwitchState2 = 3
    end
end

r96lib.hook_behavior(id_bhvEndToad, false, nil, bhv_end_toad_render96_loop)

id_bhvRender96Sleeper = r96lib.hook_behavior(nil, false, bhv_sleeper_init, bhv_sleeper_loop, OBJ_LIST_DEFAULT, "Sleeper")

hook_event(HOOK_UPDATE, toad_talk_update)
hook_event(HOOK_ON_DIALOG, toad_on_dialog)
hook_event(HOOK_ALLOW_INTERACT, toad_allow_interact)
hook_event(HOOK_ON_OBJECT_RENDER, toad_sleeper_render)
hook_event(HOOK_ON_HUD_RENDER_BEHIND, toad_sleeper_render_done)
hook_event(HOOK_BEFORE_MARIO_UPDATE, function (m) if m.playerIndex == 0 then toad_sleeper_render_done() end end)
hook_event(HOOK_ON_SET_MARIO_ACTION, toad_bowser_beaten)
