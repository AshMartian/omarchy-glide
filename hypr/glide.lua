-- Smooth, reduced-sensitivity four-finger scrolling.
-- Focus mode belongs to the user settings; gestures never override it.
-- All distances are logical pixels, independent of monitor scaling.
-- Version-checked helper uses Hyprland's native viewport API, without focusing.
hl.plugin.load(os.getenv("HOME") .. "/.local/lib/glide/glide.so")
hl.layer_rule({match={namespace="^glide-launchpad$"},blur=true,ignore_alpha=0.05,no_anim=true})
-- Plugin loading is deferred while a config is being evaluated. Resolve its
-- namespace at gesture time rather than asserting during configuration load.
local function native_viewport()
  return hl.plugin and hl.plugin.glide
end
local function trace() end

local gesture_active, coast_active = false, false
local gesture_pending=false
local bar_navigation_active=false
local bar_navigation_generation=0

local last_active_address
hl.on("window.active", function()
  local active = hl.get_active_window()
  local address = active and active.address
  if address == last_active_address then return end
  last_active_address = address
  local pull=native_viewport()
  if pull and pull.fullscreen_pull then pull.fullscreen_pull("cancel",0) end
  trace("focus", "drag="..tostring(gesture_active).." coast="..tostring(coast_active))
  if gesture_active or coast_active or bar_navigation_active or o.glide_overview_open then return end
  hl.timer(function()
    local viewport = native_viewport()
    if not gesture_active and not coast_active and viewport and viewport.close_edge then viewport.close_edge() end
  end, {timeout=25,type="oneshot"})
end)

-- Smooth scrolling owns the viewport until drag/coast completes. Focus fitting
-- must be disabled during this time: the move dispatcher also changes focus.
local gesture_workspace
local sensitivity, reverse, enabled, inertia, momentum
local reveal_edges, overview_enabled = false, true
local pull_threshold=110
local velocity, last_time, last_delta_time = 0, nil, nil
local coast_velocity, coast_remaining = 0, 0
local generation = 0
local coast_timer
local movement = 0

local function read_preferences()
  enabled, sensitivity, reverse, inertia, momentum = true, 0.65, false, true, 0.35
  overview_enabled, pull_threshold, reveal_edges = true, 110, true
  local file = io.open(os.getenv("HOME") .. "/.config/omarchy/plugin-settings/io.github.ashmartian.glide.json", "r")
  if not file then return end
  local raw = file:read(65536) or ""; file:close()
  local function boolean(key, fallback)
    local value = raw:match('"' .. key .. '"%s*:%s*(%a+)')
    if value == "true" then return true elseif value == "false" then return false end
    return fallback
  end
  local function number(key, fallback, low, high)
    local value = tonumber(raw:match('"' .. key .. '"%s*:%s*([%d.eE+%-]+)'))
    if not value or value ~= value or math.abs(value) == math.huge then return fallback end
    return math.max(low, math.min(high, value))
  end
  enabled = boolean("fourFingerEnabled", true)
  reverse = boolean("fourFingerReverse", false)
  inertia = boolean("fourFingerInertia", true)
  reveal_edges = boolean("edgeLaunchpad",true)
  overview_enabled = boolean("overviewEnabled", true)
  sensitivity = number("fourFingerSensitivity",65,10,200)/100
  momentum = number("fourFingerMomentum",35,0,100)/100
  pull_threshold=number("fullscreenThreshold",110,60,240)
end
local function workspace_matches()
  local ws = hl.get_active_workspace()
  return ws and ws.tiled_layout == "scrolling" and ws.id == gesture_workspace
end
local function stop_timer()
  if coast_timer then coast_timer:set_enabled(false); coast_timer = nil end
end
local function complete(settle)
  trace("complete", "settle="..tostring(settle).." drag="..tostring(gesture_active).." coast="..tostring(coast_active))
  stop_timer()
  local was_active = gesture_active or coast_active
  gesture_active, coast_active = false, false
  -- Settle once, after the whole gesture, never on individual updates.
  if settle and was_active and workspace_matches() then
    local viewport = native_viewport()
    if viewport then viewport.settle(reveal_edges) end
  end
end
local function move(delta)
  if not workspace_matches() then complete(false); return false end
  local viewport = native_viewport()
  if not viewport then complete(false); return false end
  local applied = viewport.move(delta, reveal_edges)
  if applied == nil then complete(false); return false end
  movement = movement + applied
  trace("native-move", string.format("requested=%.3f applied=%.3f total=%.3f",delta,applied,movement))
  return math.abs(applied) > 0.00001
end
local function viewport_width()
  local mon = hl.get_active_monitor()
  if not mon then return 1280 end
  return ((mon.transform or 0) % 2 == 1 and mon.height or mon.width) / (mon.scale or 1)
end
local function update(e)
  -- A swipe may start during the overview's closing tween. Resume it once
  -- the overlay releases ownership instead of discarding the whole drag.
  if gesture_pending and not o.glide_overview_open then
    gesture_pending=false
    read_preferences()
    local ws=hl.get_active_workspace()
    if enabled and ws and ws.tiled_layout=="scrolling" and native_viewport() then
      gesture_workspace=ws.id;gesture_active=true;movement=0
      velocity,last_time,last_delta_time=0,e.time_ms,nil
    end
  end
  if not gesture_active then return end
  if not workspace_matches() then complete(false); return end
  local delta = ((e.delta and e.delta.x) or 0) * sensitivity * (reverse and -1 or 1)
  local now = e.time_ms
  if delta == 0 then return end
  if now and last_time and now > last_time then
    local dt = now - last_time
    if dt <= 80 then
      local instantaneous = math.max(-6, math.min(6, delta / dt))
      -- A reversal must immediately discard momentum from the old direction.
      if velocity * instantaneous < 0 then velocity = 0 end
      velocity = velocity * 0.55 + instantaneous * 0.45
    else velocity = 0 end
  end
  last_time, last_delta_time = now, now
  move(delta)
end
local handlers = {
  start = function(e)
    trace("start", "time="..tostring(e.time_ms).." delta="..tostring(e.delta and e.delta.x))
    -- Touching again cancels the previous coast without snapping the viewport.
    generation = generation + 1
    stop_timer()
    coast_active = false
    read_preferences()
    gesture_pending=o.glide_overview_open==true
    local ws = hl.get_active_workspace()
    if o.glide_overview_open or not enabled or not ws or ws.tiled_layout ~= "scrolling" or not native_viewport() then complete(false); return end
    if o.glide_before_gesture then o.glide_before_gesture() end
    gesture_workspace = ws.id
    movement = 0
    trace("native-begin", "workspace="..tostring(ws.id))
    gesture_active = true
    velocity, last_time, last_delta_time = 0, e.time_ms, nil
    -- Hyprland sends the initial delta again in update; do not count it here.
  end,
  update = function(e) trace("update", "time="..tostring(e.time_ms).." dx="..tostring(e.delta and e.delta.x).." active="..tostring(gesture_active));update(e) end,
  finish = function(e)
    gesture_pending=false
    e = e or {}
    trace("finish", "time="..tostring(e.time_ms).." cancelled="..tostring(e.cancelled).." velocity="..tostring(velocity))
    if not gesture_active then return end
    local stale = e.time_ms and last_delta_time and e.time_ms - last_delta_time > 120
    if e.cancelled or not inertia or momentum == 0 or stale or math.abs(velocity) < 0.08 then
      complete(not e.cancelled); return
    end
    gesture_active, coast_active = false, true
    -- At most 35% of a screen of release travel, even after a violent flick.
    coast_remaining = math.min(math.abs(velocity) * 160 * momentum, viewport_width() * 0.35)
    coast_velocity = (velocity < 0 and -1 or 1) * coast_remaining / 90
    local own_generation = generation
    coast_timer = hl.timer(function()
      if own_generation ~= generation or not coast_active then return end
      local delta = math.min(math.abs(coast_velocity) * 16, coast_remaining) * (coast_velocity < 0 and -1 or 1)
      if not move(delta) then complete(true); return end
      coast_remaining = coast_remaining - math.abs(delta)
      coast_velocity = coast_velocity * math.exp(-16 / 90)
      if coast_remaining <= 0.5 or math.abs(coast_velocity) < 0.02 then complete(true) end
    end, {timeout = 16, type = "repeat"})
  end,
}
-- Bar navigation uses the same backend and edge launcher, without installing keys.
function o.glide_bar_step(direction)
  return function()
    if direction~="l" and direction~="r" then return end
    if o.glide_overview_open then return end
    complete(false)
    read_preferences()
    local viewport=native_viewport()
    if not viewport or not viewport.bar_step then return end
    bar_navigation_generation=bar_navigation_generation+1
    local own=bar_navigation_generation
    bar_navigation_active=true
    viewport.bar_step(direction=="l" and -1 or 1,reveal_edges)
    hl.timer(function() if own==bar_navigation_generation then bar_navigation_active=false end end,{timeout=100,type="oneshot"})
  end
end
-- Named hook lets diagnostics replay real gesture handlers on a test workspace.
o.glide_scrolling_navigation = handlers

hl.on("workspace.active", function() local ws=hl.get_active_workspace();trace("workspace", "current="..tostring(ws and ws.id).." gesture="..tostring(gesture_workspace));if (gesture_active or coast_active) and not workspace_matches() then complete(false) end end)
hl.on("config.unload", function()
  stop_timer()
  gesture_pending=false
  local viewport = native_viewport()
  if viewport and viewport.fullscreen_pull then viewport.fullscreen_pull("cancel",0) end
  if viewport and viewport.preview_end then viewport.preview_end() end
  if viewport and viewport.close_edge then viewport.close_edge() end
end)

-- Overview owns focus while open; horizontal swipes never move windows behind it.
o.glide_overview_open = false
local overview_render_rule = hl.window_rule({name="glide-live-previews",match={class=".*"},render_unfocused=true})
overview_render_rule:set_enabled(false)
handlers.cancel = function() complete(false) end
function o.glide_set_overview_mode(open)
  o.glide_overview_open = open == true
  overview_render_rule:set_enabled(o.glide_overview_open)
  local viewport = native_viewport()
  if viewport then
    if o.glide_overview_open and viewport.close_edge then viewport.close_edge() end
    if o.glide_overview_open and viewport.preview_begin then viewport.preview_begin()
    elseif not o.glide_overview_open and viewport.preview_end then viewport.preview_end() end
  end
  complete(false)
end
function o.glide_open_window_overview()
  read_preferences()
  if not overview_enabled then return end
  if o.glide_overview_open then hl.exec_cmd("omarchy-shell -q glide close"); return end
  complete(false)
  if o.glide_before_gesture then o.glide_before_gesture() end
  local viewport = native_viewport()
  if viewport and viewport.close_edge then viewport.close_edge() end
  hl.exec_cmd("omarchy-shell -q glide open")
end
-- A vertical gesture owns a continuous overview progress value. The initial
-- delta is delivered again in update, just like the horizontal gesture.
local vertical_active, vertical_base, vertical_progress = false, 0, 0
local vertical_time, vertical_velocity, vertical_travel
local vertical_mode, fullscreen_distance = "idle", 0
local FULLSCREEN_DEADZONE = 8
local overview_handlers = {
  start=function(e)
    read_preferences()
    local viewport=native_viewport()
    if not viewport or not viewport.overview_frame then return end
    complete(false)
    if viewport.fullscreen_pull then viewport.fullscreen_pull("cancel",0) end
    if o.glide_before_gesture then o.glide_before_gesture() end
    viewport.close_edge()
    if viewport.preview_end then viewport.preview_end() end
    local mon=hl.get_active_monitor()
    local height=mon and mon.height/(mon.scale or 1) or 800
    vertical_travel=math.max(180,math.min(300,height*0.36))
    vertical_active=true
    vertical_base=o.glide_overview_open and 1 or 0
    vertical_progress=vertical_base
    vertical_time,vertical_velocity=e.time_ms,0
    fullscreen_distance=0
    vertical_mode=vertical_base==1 and "overview" or "pending"
    if vertical_mode=="overview" then viewport.overview_frame("begin",1,"glide") end
  end,
  update=function(e)
    if not vertical_active then return end
    local dy=(e.delta and e.delta.y) or 0
    local viewport=native_viewport()
    if not viewport then vertical_active=false;return end
    if vertical_mode=="pending" then
      if dy==0 then return end
      if dy>0 then
        vertical_mode=viewport.fullscreen_pull and viewport.fullscreen_pull("begin",0) and "fullscreen" or "ignore"
      elseif overview_enabled then
        vertical_mode="overview";viewport.overview_frame("begin",0,"glide")
      else vertical_mode="ignore" end
    end
    if vertical_mode=="fullscreen" then
      fullscreen_distance=math.max(0,fullscreen_distance+dy)
      local applied=viewport.fullscreen_pull("update",math.max(0,(fullscreen_distance-FULLSCREEN_DEADZONE)/pull_threshold))
      if applied==nil then vertical_mode="ignore" end
      return
    end
    if vertical_mode~="overview" then return end
    local delta=-dy/vertical_travel
    local now=e.time_ms
    if now and vertical_time and now>vertical_time then
      local dt=now-vertical_time
      vertical_velocity=dt<=80 and (vertical_velocity*0.5+delta/dt*0.5) or 0
    end
    vertical_time=now
    vertical_progress=math.max(0,math.min(1,vertical_progress+delta))
    viewport.overview_frame("update",vertical_progress,"glide")
  end,
  finish=function(e)
    if not vertical_active then return end
    vertical_active=false;e=e or {}
    local viewport=native_viewport()
    if not viewport then return end
    if vertical_mode=="fullscreen" then
      viewport.fullscreen_pull(e.cancelled and "cancel" or "end",0);vertical_mode="idle";return
    end
    if vertical_mode~="overview" then vertical_mode="idle";return end
    vertical_mode="idle"
    local velocity=(e.time_ms and vertical_time and e.time_ms-vertical_time>100) and 0 or vertical_velocity
    local projected=vertical_progress+math.max(-0.15,math.min(0.15,velocity*90))
    local goal=e.cancelled and vertical_base or (projected>=0.5 and 1 or 0)
    viewport.overview_frame("end",goal,"glide")
  end,
}

o.glide_overview_navigation=overview_handlers
-- Plugin loading is deferred during configuration. Register only when its
-- ABI-checked backend is ready; remove matching unmodified swipes without
-- raising errors when a stock direction has already been customized.
local registration
registration=hl.timer(function()
  local backend=native_viewport()
  if not backend or not backend.claim_four_finger_swipes then return end
  backend.claim_four_finger_swipes()
  hl.gesture({fingers=4,direction="horizontal",disable_inhibit=true,action=handlers})
  hl.gesture({fingers=4,direction="vertical",disable_inhibit=true,action=overview_handlers})
  registration:set_enabled(false)
end,{timeout=50,type="repeat"})
