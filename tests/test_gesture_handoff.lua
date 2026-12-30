-- Run from the repository root with: lua tests/test_gesture_handoff.lua
local moved=0
local registrations,timers={},{}
local backend={claim_four_finger_swipes=function()end,move=function(delta) moved=moved+delta;return delta end,settle=function()end}
o={}
hl={
 plugin={glide=backend,load=function()end},
 layer_rule=function()end,
 window_rule=function()return {set_enabled=function()end}end,
 on=function()end,
 timer=function(callback)table.insert(timers,callback);return {set_enabled=function()end}end,
 gesture=function(spec)table.insert(registrations,spec)end,
 get_active_workspace=function()return {id=1,tiled_layout="scrolling"}end,
 get_active_monitor=function()return {width=1280,height=832,scale=1}end,
}
local realOpen=io.open
io.open=function(path,mode)if path:find('plugin%-settings')then return nil end;return realOpen(path,mode)end
dofile('hypr/glide.lua')
for _,callback in ipairs(timers)do callback()end
assert(#registrations==2,'must register both four-finger axes')
for _,spec in ipairs(registrations)do
 assert(spec.fingers==4 and spec.disable_inhibit==true,'apps must not inhibit Glide four-finger gestures')
end
local handler=o.glide_scrolling_navigation
o.glide_overview_open=true
handler.start({time_ms=0,delta={x=0}})
handler.update({time_ms=16,delta={x=-12}})
assert(moved==0,'must not move behind an open overview')
o.glide_overview_open=false
handler.update({time_ms=32,delta={x=-12}})
assert(moved<0,'must resume the same drag after overview closes')
handler.finish({time_ms=48,cancelled=true})
local stopped=moved
handler.update({time_ms=64,delta={x=-12}})
assert(moved==stopped,'finished gestures must release movement')
handler.start({time_ms=100,delta={x=0}})
handler.update({time_ms=116,delta={x=12}})
assert(moved>stopped,'next gesture must start normally')
handler.finish({time_ms=132,cancelled=true})
io.open=realOpen
print('Overview close handoff and gesture release passed')
