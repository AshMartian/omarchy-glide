function bounded(value,fallback,low,high){return typeof value==='number'&&isFinite(value)?Math.max(low,Math.min(high,value)):fallback;}
function settings(data){data=data&&typeof data==='object'?data:{};return {
 fourFingerEnabled:data.fourFingerEnabled!==false,
 fourFingerSensitivity:bounded(data.fourFingerSensitivity,65,10,200),
 fourFingerReverse:data.fourFingerReverse===true,
 fourFingerInertia:data.fourFingerInertia!==false,
 fourFingerMomentum:bounded(data.fourFingerMomentum,35,0,100),
 edgeLaunchpad:data.edgeLaunchpad!==false,
 barEnabled:data.barEnabled!==false,
 barReverse:data.barReverse===true,
 barSensitivity:bounded(data.barSensitivity,100,25,300),
 barRepeatDelay:bounded(data.barRepeatDelay,180,80,600),
 barWidth:bounded(data.barWidth,160,80,400),
 overviewEnabled:data.overviewEnabled!==false,
 fullscreenThreshold:bounded(data.fullscreenThreshold,110,60,240),
 closeSensitivity:bounded(data.closeSensitivity,65,20,100)
};}
function parseSettings(raw){try{return settings(JSON.parse(raw));}catch(error){return settings({});}}
if(typeof module!=='undefined')module.exports={settings:settings,parseSettings:parseSettings};
