require("/constants")

local function ukikis_update()
    local o = obj_get_first_with_behavior_id(id_bhvUkiki)
    while o ~= nil do
        obj_return_home_if_lost(o)
        o = obj_get_next_with_same_behavior_id(o)
    end
end

hook_event(HOOK_UPDATE, ukikis_update)
