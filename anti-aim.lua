-- === REFRAG AA SCRIPT FOR CS2 FATALITY ===

-- === UI ELEMENTS ===
local tab_name = "lua>elements a"

-- Main enable checkbox
local enabled = gui.checkbox(gui.control_id('def_aa_enabled'))
local enabled_row = gui.make_control('~ RefragAA', enabled)

-- Mode selection (only 2 modes: Defensive AA and Manual AA)
local mode = gui.combo_box(gui.control_id('def_aa_mode'))
local mode_defensive = gui.selectable(gui.control_id('def_aa_mode_defensive'), 'Defensive AA')
local mode_manual = gui.selectable(gui.control_id('def_aa_mode_manual'), 'Manual AA')
mode:add(mode_defensive)
mode:add(mode_manual)
local mode_row = gui.make_control('AA Mode', mode)

-- Helper function to get selected mode index from bits
local function get_mode_index()
    local bits_obj = mode:get_value():get()
    local bits_num = nil
    
    -- Try tonumber first
    bits_num = tonumber(bits_obj)
    
    -- If that fails, try calling get() on the bits object directly
    if not bits_num and type(bits_obj) == "userdata" then
        if bits_obj.get then
            local result = bits_obj:get()
            if type(result) == "number" then
                bits_num = result
            end
        end
    end
    
    -- If we have a number, check which bit is set (bits are 0-indexed)
    if bits_num then
        for i = 0, 1 do  -- Only 2 modes now (0 = Defensive, 1 = Manual)
            local bit_mask = bit.lshift(1, i)
            if bit.band(bits_num, bit_mask) ~= 0 then
                return i
            end
        end
    end
    
    -- Fallback: return 0 (Defensive AA)
    return 0
end

-- === MANUAL AA SETTINGS ===
local manual_yaw = gui.slider(gui.control_id('manual_yaw'), -180, 180)
local manual_yaw_row = gui.make_control('Yaw °', manual_yaw)
manual_yaw:get_value():set(0)

local manual_pitch = gui.slider(gui.control_id('manual_pitch'), -89, 89)
local manual_pitch_row = gui.make_control('Pitch °', manual_pitch)
manual_pitch:get_value():set(0)

-- === ADD TO GUI ===
local group = gui.ctx:find(tab_name)
if group then
    group:add(enabled_row)
    group:add(mode_row)
    
    -- Manual AA settings
    group:add(manual_yaw_row)
    group:add(manual_pitch_row)
end

-- === VARIABLES ===
local checker = 0
local defensive = false

-- === CONSTANTS ===
local FL_FROZEN = bit.lshift(1, 6)
local IN_ATTACK = bit.lshift(1, 0)
local IN_ATTACK2 = bit.lshift(1, 11)

-- === VISIBILITY HANDLER ===
local function update_visibility()
    local mode_index = get_mode_index()
    local is_enabled = enabled:get_value():get()
    
    local is_manual = mode_index == 1
    
    -- Mode selection only visible when enabled
    mode_row:set_visible(is_enabled)
    
    -- Manual AA settings only visible when enabled and manual mode selected
    manual_yaw_row:set_visible(is_enabled and is_manual)
    manual_pitch_row:set_visible(is_enabled and is_manual)
end

-- Callback dla zmiany wartości
enabled:add_callback(update_visibility)
mode:add_callback(update_visibility)

-- Inicjalna widoczność
update_visibility()

-- === HELPER FUNCTIONS ===
local function random_float(min, max)
    return min + math.random() * (max - min)
end

-- Calculate angle to enemy
local function calculate_angle_to_enemy(local_pos, enemy_pos)
    -- Calculate delta manually (vector subtraction might not work)
    local dx = enemy_pos.x - local_pos.x
    local dy = enemy_pos.y - local_pos.y
    local dz = enemy_pos.z - local_pos.z
    
    local yaw = math.deg(math.atan2(dy, dx))
    local distance_2d = math.sqrt(dx * dx + dy * dy)
    local pitch = math.deg(math.atan2(-dz, distance_2d))
    return yaw, pitch
end

-- Get optimal defensive angle based on enemy positions
local function get_defensive_angle(local_pawn)
    local best_yaw = 0
    local best_pitch = -89  -- Look down to protect head
    local max_threat = 0
    
    if not local_pawn or not local_pawn.m_vecOrigin then
        return best_yaw, best_pitch
    end
    
    local local_pos = local_pawn.m_vecOrigin:get()
    local local_eye_pos = local_pos
    if local_pawn.m_vecViewOffset then
        local view_offset = local_pawn.m_vecViewOffset:get()
        local_eye_pos = vector(local_pos.x, local_pos.y, local_pos.z + view_offset.z)
    end
    
    -- Get local controller for team check
    local local_controller = entities.get_local_controller()
    if not local_controller then
        return random_float(-180, 180), random_float(-89, -70)
    end
    
    local local_team = local_controller.m_iTeamNum:get()
    
    -- Check all players - try different API methods
    local players = nil
    if entities.get_players then
        players = entities.get_players()
    end
    
    -- If get_players doesn't exist, iterate through entities manually
    if not players then
        -- Fallback: use random defensive angle if we can't get players
        return random_float(-180, 180), random_float(-89, -70)
    end
    
    for i = 1, #players do
        local player = players[i]
        if not player then break end
        
        -- Check if player is alive
        if not player:is_alive() then goto continue end
        
        -- Get controller - try different methods
        local controller = nil
        if player.get_controller then
            controller = player:get_controller()
        elseif player.controller then
            controller = player.controller
        end
        
        if not controller then goto continue end
        
        -- Skip teammates
        if controller.m_iTeamNum and controller.m_iTeamNum:get() == local_team then goto continue end
        
        -- Get enemy pawn - try different methods
        local enemy_pawn = nil
        if controller.get_pawn then
            enemy_pawn = controller:get_pawn()
        elseif controller.pawn then
            enemy_pawn = controller.pawn
        end
        
        if not enemy_pawn or not enemy_pawn.m_vecOrigin then goto continue end
        
        local enemy_pos = enemy_pawn.m_vecOrigin:get()
        
        -- Calculate distance (vector subtraction might not work, calculate manually)
        local dx = enemy_pos.x - local_pos.x
        local dy = enemy_pos.y - local_pos.y
        local dz = enemy_pos.z - local_pos.z
        local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
        
        -- Skip if too far
        if distance > 2000 or distance < 10 then goto continue end
        
        -- Calculate angle to enemy
        local yaw_to_enemy, pitch_to_enemy = calculate_angle_to_enemy(local_eye_pos, enemy_pos)
        
        -- Calculate threat level (closer = more threat)
        local threat = 1.0 / (distance / 100.0 + 1.0)
        
        -- If this enemy is more threatening, adjust angle to make it harder to hit head
        if threat > max_threat then
            max_threat = threat
            
            -- Calculate angle away from enemy (opposite direction + random offset)
            best_yaw = yaw_to_enemy + 180 + random_float(-30, 30)
            
            -- Keep yaw in valid range
            while best_yaw > 180 do best_yaw = best_yaw - 360 end
            while best_yaw < -180 do best_yaw = best_yaw + 360 end
            
            -- Pitch down to protect head, with some variation
            best_pitch = -89 + random_float(-5, 5)
        end
        
        ::continue::
    end
    
    -- If no enemies found, use random defensive angle
    if max_threat == 0 then
        best_yaw = random_float(-180, 180)
        best_pitch = random_float(-89, -70)
    end
    
    return best_yaw, best_pitch
end

-- === MAIN LOGIC ===

-- Create move callback dla tickbase tracking
local function on_create_move(cmd)
    if not game.engine:in_game() then return end
    
    local Pawn = entities.get_local_pawn()
    if not Pawn or not Pawn:is_alive() then return end
    
    -- Tickbase tracking dla defensives
    if Pawn.m_nTickBase then
        local tickbase = Pawn.m_nTickBase:get()
        defensive = math.abs(tickbase - checker) >= 3
        checker = math.max(tickbase, checker or 0)
    end
end

-- Player spawn callback
local function on_player_spawn(event)
    local Player = entities.get_local_controller()
    if not Player then return end
    
    local Victim = event:get_controller("userid")
    if not Victim or Victim ~= Player then return end
    
    checker = 0
    defensive = false
end

-- Run command callback - główna logika AA
local function on_run_command(cmd)
    if not enabled:get_value():get() or not game.engine:in_game() then return end

    local Pawn = entities.get_local_pawn()
    if not Pawn or not Pawn:is_alive() then return end
    
    -- Sprawdź czy gracz jest zamrożony
    if Pawn.m_fFlags then
        local flags = Pawn.m_fFlags:get()
        if bit.band(flags, FL_FROZEN) == FL_FROZEN then return end
    end
    
    -- Sprawdź przyciski
    local buttons = cmd.buttons
    if buttons and (bit.band(buttons, IN_ATTACK) == IN_ATTACK or 
       bit.band(buttons, IN_ATTACK2) == IN_ATTACK2) then
        return
    end

    local current_mode = get_mode_index()
    local Viewangles = cmd:get_viewangles()

    -- === 1. DEFENSIVE AA MODE ===
    if current_mode == 0 then
        -- Calculate optimal defensive angle based on enemy positions
        local yaw, pitch = get_defensive_angle(Pawn)
        cmd:set_viewangles(vector(pitch, yaw, 0))

    -- === 2. MANUAL AA MODE ===
    elseif current_mode == 1 then
        local manual_yaw_val = manual_yaw:get_value():get()
        local manual_pitch_val = manual_pitch:get_value():get()
        cmd:set_viewangles(vector(manual_pitch_val, manual_yaw_val, 0))
    end

    -- Rotate movement
    cmd:rotate_movement(Viewangles.y)
end

-- === REJESTRACJA CALLBACKÓW ===
events.create_move:add(on_create_move)

-- Player spawn wymaga dodania listenera
mods.events:add_listener("player_spawn")
events.event:add(function(event)
    if event:get_name() == "player_spawn" then
        on_player_spawn(event)
    end
end)

-- Use create_move event for anti-aim logic
events.create_move:add(on_run_command)

-- Notification o załadowaniu
gui.notify:add(gui.notification("[RefragAA]", "Script loaded successfully!", draw.textures.icon_info))
print("[RefragAA] Script loaded!")
print("[RefragAA] Modes: Defensive AA, Manual AA")
