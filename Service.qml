pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons 1.0 as Commons
import qs.Ui 1.0 as Ui
import "Model.js" as Model

Item {
  id: root
  property bool opened: false
  property string frameStream:""
  property var frameParts:[]
  property int framePartCount:0
  property int frameReceived:0
  Timer {id:frameTimeout;interval:1000;onTriggered:root.clearFrameStream()}
  function clearFrameStream(){frameStream="";frameParts=[];framePartCount=0;frameReceived=0;frameTimeout.stop();}
  function receiveOverview(raw) {
    let frame=JSON.parse(raw)
    if(typeof frame.stream!=="string"){gestureFrame(frame);return;}
    if(typeof frame.chunk!=="string"||frame.chunk.length>400||!Number.isInteger(frame.part)||!Number.isInteger(frame.parts)||frame.parts<1||frame.parts>4096||frame.part<0||frame.part>=frame.parts)throw new Error("Invalid snapshot framing")
    if(frameStream!==frame.stream){clearFrameStream();frameStream=frame.stream;framePartCount=frame.parts;}
    if(framePartCount!==frame.parts)throw new Error("Snapshot framing changed")
    if(frameParts[frame.part]===undefined){frameParts[frame.part]=frame.chunk;frameReceived++;}
    frameTimeout.restart()
    if(frameReceived===framePartCount){let body=frameParts.join("");clearFrameStream();gestureFrame(JSON.parse(body));}
  }
  property bool tracking: false
  property real targetProgress: 0
  property real progress: focusPlanPending ? 1 : (presentationReady ? targetProgress : 0)
  property bool previewWaitExpired: false
  property bool sessionReady:false
  property bool preparingFocus: false
  property bool releaseKeyboardForFocus: false
  property bool focusForGesture: false
  property bool focusPlanPending: false
  property string hoveredAddress: ""
  property bool hoverArmed:false
  property real hoverAnchorX:0
  property real hoverAnchorY:0
  property real pointerX:0
  property real pointerY:0
  property string resizingAddress:""
  property var resizeState:null
  property real desiredWidth:0
  property bool resizeDirty:false
  Timer {id:resizeSend;interval:32;repeat:true;running:!!root.resizingAddress&&root.resizeDirty;onTriggered:root.sendResize(root.desiredWidth)}
  readonly property bool presentationReady: wallpaper.ready && (sessionReady || visiblePreviewsReady() || previewWaitExpired)
  readonly property bool interactive: opened && !tracking && progress > 0.999 && targetProgress === 1
  Behavior on progress {
    NumberAnimation {duration:Commons.Style.duration(root.tracking?40:220);easing.type:root.tracking?Easing.Linear:Easing.OutCubic}
  }
  onProgressChanged: {
    if(opened&&!tracking&&!preparingFocus&&targetProgress===0&&progress<0.001)Qt.callLater(finishClose)
    if(interactive&&!warming)warmTimer.restart()
  }
  onPresentationReadyChanged:if(opened&&presentationReady)Qt.callLater(function(){if(root.opened&&root.presentationReady)root.sessionReady=true;})
  onInteractiveChanged:if(interactive){resetHover();if(!warming)warmTimer.restart();}
  readonly property string pluginDir:Quickshell.env("GLIDE_PLUGIN_DIR")||Quickshell.env("HOME")+"/.config/omarchy/plugins/io.github.ashmartian.glide"
  property string eventTarget:"glide"
  readonly property string safeTarget:/^[A-Za-z0-9_-]{1,64}$/.test(eventTarget)?eventTarget:"glide"
  readonly property string backgroundLink:Quickshell.env("HOME")+"/.local/state/omarchy/current/background"
  property string resolvedWallpaper:""
  property int wallpaperVersion:0
  readonly property string wallpaperPath:Quickshell.env("GLIDE_WALLPAPER")||resolvedWallpaper||backgroundLink
  function refreshWallpaper(){if(!wallpaperPathProc.running)wallpaperPathProc.running=true;}
  Process {
    id:wallpaperPathProc
    command:["readlink","-f",root.backgroundLink]
    stdout:StdioCollector {onStreamFinished:{let next=String(text||"").trim();if(next.length>0&&next.length<4096){root.resolvedWallpaper=next;root.wallpaperVersion++;}}}
  }
  FileView {path:root.backgroundLink;preload:false;watchChanges:true;printErrors:false;onFileChanged:root.refreshWallpaper()}
  FileView {path:Quickshell.env("HOME")+"/.local/state/omarchy/current";preload:false;watchChanges:true;printErrors:false;onFileChanged:root.refreshWallpaper()}
  Settings {id:settingsPanel}
  Launchpad {id:launchpad;enabled:settingsPanel.preferences.edgeLaunchpad}
  onOpenedChanged:if(opened)launchpad.dismiss(true)
  property alias settingsOpened:settingsPanel.opened
  property bool settingsHostAvailable:false
  property bool settingsIntegrationReady:false
  property bool settingsHookPresent:false
  FileView {path:Quickshell.env("HOME")+"/.config/omarchy/plugins/intelligentwolf.settings/manifest.json";watchChanges:true;printErrors:false;onLoaded:{try{root.settingsHostAvailable=JSON.parse(text()).version==="1.0.0";}catch(error){root.settingsHostAvailable=false;}}
    onLoadFailed:root.settingsHostAvailable=false;onFileChanged:reload()}
  FileView {path:Quickshell.env("HOME")+"/.config/omarchy/plugin-settings/io.github.ashmartian.glide.integration.json";watchChanges:true;printErrors:false;onLoaded:{try{root.settingsIntegrationReady=JSON.parse(text()).installed===true;}catch(error){root.settingsIntegrationReady=false;}}
    onLoadFailed:root.settingsIntegrationReady=false;onFileChanged:reload()}
  FileView {path:Quickshell.env("HOME")+"/.config/omarchy/plugins/intelligentwolf.settings/pages/Pointer.qml";watchChanges:true;printErrors:false;onLoaded:root.settingsHookPresent=text().indexOf("// BEGIN GLIDE SETTINGS (managed by Glide setup)")>=0;onLoadFailed:root.settingsHookPresent=false;onFileChanged:reload()}
  function showSettings(){
    if(opened)close()
    if(settingsHostAvailable&&settingsIntegrationReady&&settingsHookPresent)Quickshell.execDetached(["omarchy-shell","shell","summon","intelligentwolf.settings",'{"page":"pointer"}'])
    else settingsPanel.opened=!settingsPanel.opened
  }
  property var clients: []
  property string snapshotKey: ""
  property string draggedAddress: ""
  property var dragOrder: []
  property bool suppressTap: false
  Timer {id:tapRearm;interval:0;onTriggered:root.suppressTap=false}
  property bool freezePreviews: false
  Timer {id:previewResume;interval:220;onTriggered:root.freezePreviews=false}
  property real dragWidth: 0
  property real dragHeight: 0
  property real lastRouteX: -10000
  property real lastRouteY: -10000
  readonly property var displayedClients:dragOrder.length?Model.ordered(clients,dragOrder):clients
  property string dropTarget: ""
  property string closePendingAddress: ""
  property string focusAddress: ""
  property real closeDistance: 0
  property string closeAddress: ""
  property bool closeLocked: false
  property bool wheelTracking:false
  property bool closeCommitting:false
  property real closeOffset:0
  property real closeBaseHeight:1
  property real closeBaseY:0
  Behavior on closeOffset {
    enabled:!root.wheelTracking
    NumberAnimation {id:closeTween;duration:Commons.Style.duration(root.closeCommitting?160:180);easing.type:Easing.OutCubic}
  }
  Timer {id:closeReturn;interval:Commons.Style.duration(180)+16;onTriggered:if(!root.wheelTracking&&!root.closeCommitting){root.closeAddress="";root.closeDistance=0;}}
  Timer {id:closeCommit;interval:Commons.Style.duration(160)+16;onTriggered:root.commitWindowScroll()}
  property var previewReady: ({})
  property var cacheReady: ({})
  property int warmIndex: 0
  property bool warming: false
  property string targetScreenName: ""
  readonly property var activeScreen: {
    let screens=Quickshell.screens
    for(let i=0;i<screens.length;i++)if(screens[i].name===targetScreenName)return screens[i]
    return screens.length?screens[0]:null
  }
  Commons.Translations {id:strings;directory:Qt.resolvedUrl("i18n")}
  Component.onCompleted:{Hyprland.dispatch("function() if o.glide_set_overview_mode then o.glide_set_overview_mode(false) end end");prepareTimer.start();refreshWallpaper();}
  Timer {
    id:prepareTimer;interval:100
    onTriggered:if(!root.opened)Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.overview_frame then hl.plugin.glide.overview_frame('prepare',0,'"+root.safeTarget+"') end end")
  }
  function visiblePreviewsReady() {
    // Offscreen clients are warmed only once the desktop is fully covered.
    let ready=previewReady
    for(let i=0;i<clients.length;i++) {
      let w=clients[i]
      if(w.desktopX<panel.width&&w.desktopX+w.width>0&&w.desktopY<panel.height&&w.desktopY+w.height>0&&!ready[w.address])return false
    }
    return true
  }
  function beginSession(frame) {
    openDeadline.stop();settingsPanel.opened=false;settingsPanel.needsSetup=false
    cancelResize();cancelWindowScroll()
    sessionReady=false;cacheReady=({});previewReady=({});hoverArmed=false;hoveredAddress=""
    if(frame.cursor){pointerX=frame.cursor.x;pointerY=frame.cursor.y;}
    hoverAnchorX=pointerX;hoverAnchorY=pointerY
    draggedAddress="";dragOrder=[];suppressTap=false;tapRearm.stop();freezePreviews=false;previewResume.stop()
    warming=false;warmTimer.stop();focusTimer.stop();focusStage.stop();preparingFocus=false;releaseKeyboardForFocus=false;focusForGesture=false;focusPlanPending=false
    if(frame.monitor)targetScreenName=frame.monitor
    if(frame.snapshot) {
      clients=Model.windows(frame.snapshot);snapshotKey=JSON.stringify(clients)
    }
    closeLocked=false;closeDistance=0;warmIndex=0
    previewWaitExpired=false;previewWait.restart()
    tracking=frame.phase==="begin"
    opened=true
    if(presentationReady)sessionReady=true
    targetProgress=frame.progress||0
    Hyprland.dispatch("function() if o.glide_set_overview_mode then o.glide_set_overview_mode(true) end end")
    Hyprland.refreshToplevels()
  }
  function gestureFrame(frame) {
    if(String(frame.target||"glide")!==safeTarget)return
    if(frame.phase==="prepare") {
      if(!opened&&frame.snapshot){if(frame.monitor)targetScreenName=frame.monitor;clients=Model.windows(frame.snapshot);snapshotKey=JSON.stringify(clients);Hyprland.refreshToplevels();}
      return
    }
    if(frame.phase==="begin"||frame.phase==="open") {
      let exitCandidate=opened&&frame.phase==="begin"&&frame.progress>=0.5&&hoverArmed?windowAt(pointerX,pointerY):""
      if(!opened)beginSession(frame)
      else {
        focusStage.stop();focusTimer.stop();preparingFocus=false;focusPlanPending=false;releaseKeyboardForFocus=false
        cancelResize();cancelWindowScroll()
        draggedAddress="";dragOrder=[];suppressTap=false;freezePreviews=false
        warming=false;warmTimer.stop()
        if(frame.snapshot){clients=Model.windows(frame.snapshot);snapshotKey=JSON.stringify(clients);}
        tracking=frame.phase==="begin"
      }
      targetProgress=frame.phase==="open"?1:Math.max(0,Math.min(1,frame.progress))
      if(Model.address(exitCandidate))planGestureFocus(exitCandidate)
    } else if(frame.phase==="update"&&opened&&tracking) {
      targetProgress=Math.max(0,Math.min(1,frame.progress))
    } else if(frame.phase==="end"&&opened) {
      tracking=false;targetProgress=frame.progress>=0.5?1:0
      if(targetProgress===1&&!preparingFocus)releaseKeyboardForFocus=false
      if(targetProgress===0&&progress<0.001&&!preparingFocus)finishClose()
      else if(interactive)warmTimer.restart()
    } else if(frame.phase==="plan"&&opened) {
      if(frame.snapshot){clients=Model.windows(frame.snapshot);snapshotKey=JSON.stringify(clients);}
      focusPlanPending=false
    } else if((frame.phase==="focus"||frame.phase==="selection")&&opened) {
      if(frame.snapshot){clients=Model.windows(frame.snapshot);snapshotKey=JSON.stringify(clients);}
      preparingFocus=false;focusPlanPending=false
      if(frame.phase==="focus"){tracking=false;targetProgress=0;}
      else if(!tracking&&targetProgress===1)releaseKeyboardForFocus=false
      if(!tracking&&targetProgress===0&&progress<0.001)finishClose()
    }
  }
  Timer {id:openDeadline;interval:400;onTriggered:if(!root.opened){settingsPanel.needsSetup=true;settingsPanel.opened=true;}}
  function open() {
    openDeadline.restart()
    Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.overview_frame then hl.plugin.glide.overview_frame('open',0,'"+root.safeTarget+"') end end")
  }
  function close() {
    if(!opened)return
    focusStage.stop();focusTimer.stop();preparingFocus=false;focusPlanPending=false
    cancelResize();cancelWindowScroll()
    draggedAddress="";dragOrder=[]
    tracking=false;warming=false;warmTimer.stop()
    Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.preview_end then hl.plugin.glide.preview_end() end end")
    targetProgress=0
    if(progress<0.001)finishClose()
  }
  function finishClose() {
    if(!opened||tracking||preparingFocus||targetProgress!==0)return
    warming=false;warmTimer.stop();previewWait.stop()
    opened=false;preparingFocus=false;releaseKeyboardForFocus=false;focusPlanPending=false;draggedAddress="";dragOrder=[];suppressTap=false;freezePreviews=false;dropTarget="";prepareTimer.restart()
    Hyprland.dispatch("function() if o.glide_set_overview_mode then o.glide_set_overview_mode(false) end end")
  }
  function toggle(){if(opened)close();else open();}
  function refresh(){if(interactive&&!resizingAddress&&!warming&&!snapshot.running)snapshot.running=true;}
  function applySnapshot(raw) {
    if(!interactive||draggedAddress||resizingAddress||closeAddress||warming)return
    try {
      let next=Model.windows(JSON.parse(raw||"{}"))
      let key=JSON.stringify(next)
      if(key!==snapshotKey){snapshotKey=key;clients=next;warmIndex=0;warmTimer.restart();}
    }catch(error){console.warn("Overview snapshot unavailable");}
  }
  function preview(address) {
    let tops=Hyprland.toplevels.values
    for(let i=0;i<tops.length;i++)if(String(tops[i].address).replace(/^0x/,"")===address.replace(/^0x/,""))return tops[i].wayland
    return null
  }
  function focusWindow(address) {
    if(!Model.address(address)||!interactive||draggedAddress||resizingAddress||closeAddress||suppressTap)return
    focusAddress=address;preparingFocus=true;focusForGesture=false;releaseKeyboardForFocus=true
    warming=false;warmTimer.stop()
    focusStage.restart()
  }
  function planGestureFocus(address) {
    focusAddress=address;focusForGesture=true;preparingFocus=true;releaseKeyboardForFocus=true;focusPlanPending=true
    Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.overview_frame then hl.plugin.glide.overview_frame('plan',1,'"+safeTarget+"','"+address+"') end end")
    focusStage.restart()
  }
  Timer {
    id:focusStage;interval:40
    onTriggered: {
      if(!root.opened||!Model.address(root.focusAddress))return
      Hyprland.dispatch("function() if o.glide_set_overview_mode then o.glide_set_overview_mode(false) end; hl.dispatch(hl.dsp.focus({window='address:"+root.focusAddress+"'})); hl.dispatch(hl.dsp.layout('fit_into_view')); if o.glide_set_overview_mode then o.glide_set_overview_mode(true) end end")
      focusTimer.restart()
    }
  }
  function windowAt(x,y) {
    let chosen="",z=-1
    for(let i=0;i<cards.count;i++) {
      let card=cards.itemAt(i)
      if(card&&card.opacity>0&&x>=card.x&&x<=card.x+card.width&&y>=card.y&&y<=card.y+card.height&&card.z>=z){chosen=card.windowAddress;z=card.z;}
    }
    return chosen
  }
  function resetHover() {
    if(overviewPointer.hovered){pointerX=overviewPointer.point.scenePosition.x;pointerY=overviewPointer.point.scenePosition.y;}
    hoverAnchorX=pointerX;hoverAnchorY=pointerY;hoverArmed=false;hoveredAddress=""
  }
  function trackHover(x,y) {
    pointerX=x;pointerY=y
    if(!interactive||draggedAddress||resizingAddress||closeAddress)return
    let dx=x-hoverAnchorX,dy=y-hoverAnchorY
    if(!hoverArmed&&dx*dx+dy*dy<64)return
    hoverArmed=true;hoveredAddress=windowAt(x,y)
  }
  function beginResize(card,side,x) {
    if(!interactive||draggedAddress||resizingAddress||closeAddress)return
    warming=false;warmTimer.stop();suppressTap=true;tapRearm.stop()
    Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.preview_end then hl.plugin.glide.preview_end() end end")
    let window=card.modelData.window
    resizeState={side:side,pointer:x,width:window.width,columnX:window.x,scale:card.width/window.width,x:card.x,y:card.y,cardWidth:card.width,cardHeight:card.height,clients:clients}
    desiredWidth=window.width;resizingAddress=card.windowAddress
  }
  function previewResize(x) {
    if(!resizingAddress||!resizeState)return
    let delta=(x-resizeState.pointer)/resizeState.scale*(resizeState.side==="left"?-1:1)
    desiredWidth=Math.round(Math.max(Math.min(160,panel.width),Math.min(panel.width,resizeState.width+delta)))
    clients=resizeState.clients.map(function(window){
      if(Math.abs(window.x-root.resizeState.columnX)>2)return window
      let next={};for(let key in window)next[key]=window[key]
      next.width=root.desiredWidth;return next
    })
    resizeDirty=true
  }
  function sendResize(width) {
    if(!Model.address(resizingAddress))return
    resizeDirty=false
    Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.resize_width then hl.plugin.glide.resize_width('"+resizingAddress+"',"+Math.round(width)+") end end")
  }
  function endResize() {
    if(!resizingAddress)return
    sendResize(desiredWidth)
    if(Math.abs(desiredWidth-resizeState.width)>1){hoverArmed=true;hoveredAddress=resizingAddress;}
    resizingAddress="";resizeState=null;resizeDirty=false;snapshotKey=""
    tapRearm.restart();updateTimer.restart()
  }
  function cancelResize() {
    if(!resizingAddress||!resizeState)return
    sendResize(resizeState.width);clients=resizeState.clients
    resizingAddress="";resizeState=null;resizeDirty=false;tapRearm.restart();updateTimer.restart()
  }
  function cardFor(address) {
    for(let i=0;i<cards.count;i++){let card=cards.itemAt(i);if(card&&card.windowAddress===address)return card;}
    return null
  }
  function beginDrag(card) {
    // The pointer owns this card until release. Repacking must only move its
    // placeholder; detach the layout bindings before changing the preview order.
    let heldX=card.x,heldY=card.y
    card.x=heldX;card.y=heldY
    suppressTap=true;tapRearm.stop();freezePreviews=true;previewResume.stop()
    warming=false;warmTimer.stop()
    dragWidth=card.width;dragHeight=card.height
    dragOrder=clients.map(function(window){return window.address;})
    lastRouteX=-10000;lastRouteY=-10000
    draggedAddress=card.windowAddress
  }
  function previewDrag(x,y) {
    if(!draggedAddress||!interactive)return
    let dx=x-lastRouteX,dy=y-lastRouteY
    if(dx*dx+dy*dy<144)return
    let slots=area.slots
    let index=Model.nearest(slots,x-Commons.Style.space(30),y-Commons.Style.space(30))
    if(index<0||dragOrder[index]===draggedAddress)return
    lastRouteX=x;lastRouteY=y
    dragOrder=Model.insert(dragOrder,draggedAddress,index)
  }
  function endDrag(address) {
    if(draggedAddress!==address)return
    Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.preview_end then hl.plugin.glide.preview_end() end end")
    previewResume.restart()
    let finalOrder=dragOrder.slice()
    let index=finalOrder.indexOf(address)
    let original=clients.map(function(window){return window.address;})
    let target=index>=0&&clients[index]?clients[index].address:""
    // Keep the preview order while the compositor applies the one real move.
    clients=Model.ordered(clients,finalOrder)
    draggedAddress="";dragOrder=[];snapshotKey="";tapRearm.restart()
    if(index!==original.indexOf(address)&&Model.address(target))reorder(address,target)
    else updateTimer.restart()
  }
  function reorder(source,target) {
    if(!Model.address(source)||!Model.address(target)||source===target)return
    Hyprland.dispatch("function() if hl.plugin.glide then hl.plugin.glide.reorder('"+source+"','"+target+"') end end")
    updateTimer.restart()
  }
  function closeWindow(address) {
    if(!Model.address(address))return
    let remaining=clients.filter(function(window){return window.address!==address;})
    clients=remaining;snapshotKey=""
    closePendingAddress=address;closeWindowTimer.restart()
    updateTimer.restart()
  }
  function cancelWindowScroll() {
    if(closeCommitting){commitWindowScroll();return;}
    closeIdle.stop();closeReturn.stop();closeTween.stop()
    wheelTracking=true;closeOffset=0;closeDistance=0;closeAddress="";wheelTracking=false;closeLocked=false
  }
  function commitWindowScroll() {
    if(!closeCommitting)return
    let address=closeAddress
    closeCommitting=false;wheelTracking=false
    closeWindow(address)
    closeAddress="";closeDistance=0;closeOffset=0
  }
  function finishWindowScroll() {
    if(!wheelTracking||closeCommitting)return
    wheelTracking=false;closeDistance=0;closeOffset=0
    closeReturn.restart()
  }
  function closeWheel(address,event) {
    let phase=event.phase===undefined?Qt.NoScrollPhase:event.phase
    if(phase===Qt.ScrollMomentum){finishWindowScroll();closeIdle.restart();event.accepted=true;return;}
    if(phase===Qt.ScrollEnd){finishWindowScroll();closeIdle.restart();event.accepted=true;return;}
    if(phase===Qt.ScrollBegin&&!closeCommitting){cancelWindowScroll();closeLocked=false;}
    closeIdle.restart()
    event.accepted=true
    if(closeLocked||closeCommitting)return
    // Finger motion is opposite the content-oriented wheel delta when natural
    // scrolling is off. Reverse the previous close direction for both modes.
    let raw=event.pixelDelta.y||event.angleDelta.y/3
    let delta=raw*(event.inverted?1:-1)*(settingsPanel.preferences.closeSensitivity/100)
    delta=Math.max(-24,Math.min(24,delta))
    if(!delta)return
    if(!closeAddress) {
      if(delta<=0||!Model.address(address))return
      let card=cardFor(address)
      if(!card)return
      closeAddress=address;closeBaseHeight=card.height;closeBaseY=card.y
      closeReturn.stop();wheelTracking=true
      closeDistance=0;closeOffset=0
    }
    wheelTracking=true
    closeDistance=Math.max(0,closeDistance+delta)
    closeOffset=Math.max(0,closeDistance-4)
    if(closeOffset>=closeBaseHeight*0.4) {
      closeLocked=true;closeCommitting=true;wheelTracking=false
      closeOffset=closeBaseY+closeBaseHeight+Commons.Style.space(32)
      closeCommit.restart()
    }
  }
  function reportPreview(address, ready) {
    if (!ready) return
    let next={};for(let key in previewReady)next[key]=previewReady[key]
    next[address]=true;previewReady=next
  }
  function reportCache(address) {
    let next={};for(let key in cacheReady)next[key]=cacheReady[key]
    next[address]=true;cacheReady=next
  }
  Timer {
    id:warmTimer
    interval:300
    onTriggered: {
      if(!root.interactive||root.preparingFocus||root.resizingAddress||root.draggedAddress||root.closeAddress)return
      if(!root.warming)Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.preview_begin then hl.plugin.glide.preview_begin() end end")
      root.warming=true
      while(root.warmIndex<root.clients.length&&root.cacheReady[root.clients[root.warmIndex].address])root.warmIndex++
      if(root.warmIndex>=root.clients.length){root.warming=false;Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.preview_end then hl.plugin.glide.preview_end() end end");return;}
      let address=root.clients[root.warmIndex++].address
      Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.preview_window then hl.plugin.glide.preview_window('"+address+"') end end")
      let captureCard=root.cardFor(address);if(captureCard)captureCard.restartCapture()
      restart()
    }
  }
  Timer {id:previewWait;interval:400;onTriggered:root.previewWaitExpired=true}
  Process {
    id:snapshot
    command:["python3",root.pluginDir+"/snapshot.py"]
    stdout:StdioCollector {onStreamFinished:root.applySnapshot(text)}
  }
  Timer {
    id:closeWindowTimer;interval:50
    onTriggered:{if(Model.address(root.closePendingAddress))Hyprland.dispatch("hl.dsp.window.close({window='address:"+root.closePendingAddress+"'})");updateTimer.restart();}
  }
  Timer {id:updateTimer;interval:180;onTriggered:root.refresh()}
  Timer {interval:1000;repeat:true;running:root.interactive;onTriggered:root.refresh()}
  Timer {id:closeIdle;interval:350;onTriggered:{root.finishWindowScroll();if(!root.closeCommitting)root.closeLocked=false;}}
  Timer {
    id:focusTimer
    interval:40
    onTriggered:Hyprland.dispatch("function() if hl.plugin.glide and hl.plugin.glide.overview_frame then hl.plugin.glide.overview_frame('"+(root.focusForGesture?"selection":"focus")+"',0,'"+root.safeTarget+"') end end")
  }
  Connections {
    target:Hyprland
    function onRawEvent(event) {
      if(!event)return
      let name=String(event.name)
      if(name==="glideoverview") {
        try{root.receiveOverview(String(event.data||"{}"))}catch(error){console.warn("Overview gesture error: "+String(error))}
      } else if(root.opened&&["configreloaded","workspacev2","activespecialv2","focusedmonv2"].indexOf(name)!==-1)root.close()
      else if(!root.opened&&["activewindowv2","openwindow","closewindow","movewindowv2","windowtitlev2","workspacev2","focusedmonv2"].indexOf(name)!==-1)prepareTimer.restart()
    }
  }
  Commons.ShellIpc {
    target:"glide"
    function open():string{root.open();return "opened";}
    function close():string{root.close();return "closed";}
    function toggle():string{root.toggle();return root.opened?"opened":"closed";}
    function settings():string{root.showSettings();return "opened";}
    function status():string{return root.opened?"opened":"closed";}
    function debug():string{return JSON.stringify({opened:root.opened,tracking:root.tracking,progress:root.progress,target:root.targetProgress,hovered:root.hoveredAddress,hoverArmed:root.hoverArmed,resizing:root.resizingAddress,closing:root.closeAddress,closeOffset:root.closeOffset,closeThreshold:root.closeBaseHeight*0.4,desiredWidth:root.desiredWidth,selectionPending:root.preparingFocus,wallpaperReady:wallpaper.ready,presentationReady:root.presentationReady,count:root.clients.length,dragged:root.draggedAddress,dragOrder:root.dragOrder,placeholder:area.placeholderSlot,ready:root.previewReady,warming:root.warming,previews:root.clients.map(function(w){let card=root.cardFor(w.address);return {address:w.address,available:root.preview(w.address)!==null,live:card?card.captureHasContent:false,cached:card?card.hasCachedFrame:false,source:[w.desktopX,w.desktopY,w.width,w.height],geometry:card?[card.x,card.y,card.width,card.height]:null,destination:card?[card.slotX,card.slotY,card.modelData.width,card.modelData.height]:null};})});}
  }
  PanelWindow {
    id:panel
    screen:root.activeScreen
    // Stay mapped with an empty input region when idle: images and shaders
    // are prepared before the first finger movement, without a layer fade.
    visible:root.activeScreen!==null
    mask:Region {item:root.opened?scene:null}
    color:"transparent"
    anchors {top:true;bottom:true;left:true;right:true}
    exclusionMode:ExclusionMode.Ignore
    WlrLayershell.namespace:"glide-overview"
    WlrLayershell.layer:WlrLayer.Overlay
    WlrLayershell.keyboardFocus:root.opened&&!root.releaseKeyboardForFocus?WlrKeyboardFocus.Exclusive:WlrKeyboardFocus.None
    Item {
      id:scene
      anchors.fill:parent
      opacity:root.opened&&root.presentationReady?1:0
      HoverHandler {
        id:overviewPointer
        enabled:root.opened
        onPointChanged:root.trackHover(point.scenePosition.x,point.scenePosition.y)
      }
      Ui.BackgroundMedia {
        id:wallpaper
        anchors.fill:parent
        path:root.wallpaperPath
        version:root.wallpaperVersion
        cached:true
        constrainDecode:true
        decodeSize:Qt.size(panel.width*(panel.screen?panel.screen.devicePixelRatio:1),panel.height*(panel.screen?panel.screen.devicePixelRatio:1))
        layer.enabled:true
        layer.effect:MultiEffect {blurEnabled:true;blur:root.progress;blurMax:64;blurMultiplier:1.1;autoPaddingEnabled:false}
      }
      Rectangle {anchors.fill:parent;color:Qt.alpha(Commons.Color.background,0.40*root.progress)}
      MouseArea {anchors.fill:parent;onClicked:root.close()}
      Item {
        anchors.fill:parent
        Item {
          id:area
          anchors.fill:parent
          readonly property var slots:Model.layout(root.displayedClients,Math.max(1,width-Commons.Style.space(60)),Math.max(1,height-Commons.Style.space(60)),Commons.Style.space(24),Commons.Style.space(32))
          readonly property var placeholderSlot: {
            for(let i=0;i<slots.length;i++)if(slots[i].window.address===root.draggedAddress)return {x:slots[i].x+Commons.Style.space(30),y:slots[i].y+Commons.Style.space(30),width:slots[i].width,height:slots[i].height}
            return null
          }
          Rectangle {
            objectName:"overview-drop-placeholder"
            visible:area.placeholderSlot!==null
            x:area.placeholderSlot?area.placeholderSlot.x:0
            y:area.placeholderSlot?area.placeholderSlot.y:0
            width:area.placeholderSlot?area.placeholderSlot.width:0
            height:area.placeholderSlot?area.placeholderSlot.height:0
            radius:Commons.Style.cornerRadius
            color:Qt.alpha(Commons.Color.background,0.56)
            border.width:2
            border.color:Qt.alpha(Commons.Color.accent,0.6)
          }
          function syncSlots() {
            let keys={}
            for(let i=0;i<slots.length;i++) {
              let key=slots[i].window.address;keys[key]=true
              let found=-1
              for(let j=0;j<cardSlots.count;j++)if(cardSlots.get(j).windowKey===key){found=j;break;}
              if(found<0)cardSlots.append({windowKey:key,entry:slots[i]})
              else cardSlots.setProperty(found,"entry",slots[i])
            }
            for(let k=cardSlots.count-1;k>=0;k--)if(!keys[cardSlots.get(k).windowKey])cardSlots.remove(k)
          }
          onSlotsChanged:syncSlots()
          Component.onCompleted:syncSlots()
          ListModel {id:cardSlots;dynamicRoles:true}
          WheelHandler {
            enabled:root.interactive&&!root.draggedAddress&&!root.resizingAddress
            acceptedDevices:PointerDevice.TouchPad|PointerDevice.Mouse
            onWheel:function(event){root.closeWheel(root.windowAt(event.x,event.y),event);}
          }
          Repeater {
            id:cards
            model:cardSlots
            delegate:Item {
              id:card
              required property var entry
              readonly property var modelData:entry
              readonly property string windowAddress:modelData.window.address
              readonly property bool captureHasContent:livePreview.hasContent
              readonly property bool hasCachedFrame:previewBox.cachedReady
              function restartCapture(){livePreview.capturePaused=true;captureRestart.restart();}
              Timer {id:captureRestart;interval:160;onTriggered:livePreview.capturePaused=false}
              readonly property real slotX:modelData.x+Commons.Style.space(30)
              readonly property real slotY:modelData.y+Commons.Style.space(30)
              readonly property real displayX:root.resizingAddress===windowAddress?(root.resizeState.side==="left"?root.resizeState.x+root.resizeState.cardWidth-root.desiredWidth*root.resizeState.scale:root.resizeState.x):Model.mix(modelData.window.desktopX,slotX,root.progress)
              readonly property real displayY:(root.resizingAddress===windowAddress?root.resizeState.y:Model.mix(modelData.window.desktopY,slotY,root.progress))-(root.closeAddress===windowAddress?root.closeOffset:0)
              readonly property real headerHeight:Commons.Style.space(32)*root.progress
              x:displayX;y:displayY
              width:root.resizingAddress===windowAddress?root.desiredWidth*root.resizeState.scale:root.draggedAddress===windowAddress?root.dragWidth:Model.mix(modelData.window.width,modelData.width,root.progress)
              height:root.resizingAddress===windowAddress?root.resizeState.cardHeight:root.draggedAddress===windowAddress?root.dragHeight:Model.mix(modelData.window.height,modelData.previewHeight,root.progress)+headerHeight
              scale:drag.active?1.025:(root.closeAddress===windowAddress?1-0.04*Math.min(1,root.closeOffset/root.closeBaseHeight):1)
              Behavior on scale {NumberAnimation{duration:Commons.Style.duration(120);easing.type:Easing.OutCubic}}
              Behavior on width {enabled:root.interactive&&!drag.active&&root.resizingAddress!==card.windowAddress&&root.closeAddress!==card.windowAddress;NumberAnimation{duration:Commons.Style.duration(180);easing.type:Easing.OutCubic}}
              Behavior on height {enabled:root.interactive&&!drag.active&&root.resizingAddress!==card.windowAddress&&root.closeAddress!==card.windowAddress;NumberAnimation{duration:Commons.Style.duration(180);easing.type:Easing.OutCubic}}
              opacity:(livePreview.hasContent||previewBox.cachedReady||root.progress>0.98?1:0)*(root.closeAddress===windowAddress?Math.max(0,1-0.5*root.closeOffset/root.closeBaseHeight):1)
              z:drag.active||root.resizingAddress===windowAddress||root.closeAddress===windowAddress?100:(modelData.window.active?2:1)
              Behavior on x {enabled:root.interactive&&!drag.active&&root.resizingAddress!==card.windowAddress&&root.closeAddress!==card.windowAddress;NumberAnimation{duration:Commons.Style.duration(180);easing.type:Easing.OutCubic}}
              Behavior on y {enabled:root.interactive&&!drag.active&&root.resizingAddress!==card.windowAddress&&root.closeAddress!==card.windowAddress;NumberAnimation{duration:Commons.Style.duration(180);easing.type:Easing.OutCubic}}
              Rectangle {
                anchors.fill:parent
                radius:Commons.Style.cornerRadius
                color:Qt.alpha(Commons.Color.foreground,0.12*root.progress)
                border.color:drag.active||root.hoveredAddress===card.windowAddress||root.resizingAddress===card.windowAddress?Commons.Color.accent:Qt.alpha(Commons.Color.foreground,0.3*root.progress)
                border.width:drag.active?3:1
              }
              Item {
                id:previewBox
                property bool cachedReady:false
                readonly property real cacheScale:Math.min(panel.screen?panel.screen.devicePixelRatio:1,1600/Math.max(card.modelData.window.width,card.modelData.window.height))
                y:card.headerHeight
                width:parent.width;height:card.height-card.headerHeight
                clip:true
                ScreencopyView {
                  id:livePreview
                  width:card.modelData.window.width
                  height:card.modelData.window.height
                  property bool capturePaused:false
                  captureSource:root.opened&&!capturePaused?root.preview(card.windowAddress):null
                  live:root.opened
                  onHasContentChanged:if(hasContent){root.reportPreview(card.windowAddress,true);cachedPreview.scheduleUpdate();}
                }
                ShaderEffectSource {
                  id:cachedPreview
                  anchors.fill:parent
                  sourceItem:livePreview
                  sourceRect:Qt.rect(0,0,card.modelData.window.width,card.modelData.window.height)
                  hideSource:true
                  live:root.opened&&livePreview.hasContent&&!root.freezePreviews
                  textureSize:Qt.size(Math.round(card.modelData.window.width*previewBox.cacheScale),Math.round(card.modelData.window.height*previewBox.cacheScale))
                  onScheduledUpdateCompleted:if(livePreview.hasContent){previewBox.cachedReady=true;root.reportCache(card.windowAddress);}
                }
              }
              Text {
                x:Commons.Style.space(8);y:0
                width:parent.width-Commons.Style.space(44);height:Commons.Style.space(32)
                opacity:Math.max(0,(root.progress-0.5)*2)
                verticalAlignment:Text.AlignVCenter
                textFormat:Text.PlainText;text:modelData.window.title
                color:Commons.Color.foreground;font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.caption;elide:Text.ElideRight
              }
              Rectangle {
                id:closeButton
                enabled:root.interactive&&!root.draggedAddress&&!root.resizingAddress&&!root.closeAddress
                opacity:Math.max(0,(root.progress-0.5)*2)
                objectName:"overview-close-"+card.windowAddress
                x:card.width-width;y:0
                width:Commons.Style.space(32);height:Commons.Style.space(32)
                radius:Commons.Style.cornerRadius
                color:closeMouse.containsMouse?Qt.alpha(Commons.Color.foreground,0.20):"transparent"
                Accessible.role:Accessible.Button
                Accessible.name:strings.t("close")
                Accessible.onPressAction:root.closeWindow(card.windowAddress)
                Text {
                  anchors.centerIn:parent
                  textFormat:Text.PlainText;text:"×"
                  color:Commons.Color.foreground
                  font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.subtitle
                }
                MouseArea {
                  id:closeMouse
                  anchors.fill:parent
                  hoverEnabled:true
                  preventStealing:true
                  onClicked:root.closeWindow(card.windowAddress)
                }
              }
              Repeater {
                model:["left","right"]
                delegate:Item {
                  id:resizeGrip
                  required property string modelData
                  objectName:"overview-resize-"+modelData+"-"+card.windowAddress
                  z:30
                  x:modelData==="left"?-Commons.Style.space(5):card.width-Commons.Style.space(7)
                  y:card.headerHeight+Commons.Style.space(5)
                  width:Commons.Style.space(12);height:Math.max(0,card.height-y-Commons.Style.space(5))
                  visible:root.progress>0.98
                  Rectangle {
                    anchors.centerIn:parent
                    width:Commons.Style.space(3);height:Math.min(Commons.Style.space(40),parent.height)
                    radius:width/2
                    color:Commons.Color.accent
                    opacity:resizeMouse.containsMouse||resizeMouse.pressed?1:(root.hoveredAddress===card.windowAddress?0.45:0)
                    Behavior on opacity {NumberAnimation {duration:Commons.Style.duration(100)}}
                  }
                  MouseArea {
                    id:resizeMouse
                    anchors.fill:parent
                    enabled:root.interactive&&!root.draggedAddress&&!root.closeAddress&&(!root.resizingAddress||root.resizingAddress===card.windowAddress)
                    hoverEnabled:true
                    cursorShape:Qt.SizeHorCursor
                    preventStealing:true
                    onPressed:function(mouse){let p=mapToItem(null,mouse.x,mouse.y);root.beginResize(card,resizeGrip.modelData,p.x);}
                    onPositionChanged:function(mouse){if(pressed){let p=mapToItem(null,mouse.x,mouse.y);root.previewResize(p.x);}}
                    onReleased:root.endResize()
                    onCanceled:root.cancelResize()
                  }
                }
              }
              DragHandler {
                id:drag
                enabled:root.interactive&&!root.resizingAddress&&!root.closeAddress
                parent:previewBox
                target:null
                property real grabX:0
                property real grabY:0
                function moveHeldCard() {
                  let point=area.mapFromItem(null,centroid.scenePosition.x,centroid.scenePosition.y)
                  card.x=point.x-grabX;card.y=point.y-grabY
                  root.previewDrag(point.x,point.y)
                }
                onTranslationChanged:if(active)moveHeldCard()
                onActiveChanged: {
                  if(active){
                    let press=area.mapFromItem(null,centroid.scenePressPosition.x,centroid.scenePressPosition.y)
                    grabX=press.x-card.x;grabY=press.y-card.y
                    root.beginDrag(card);moveHeldCard()
                  }
                  else {
                    root.endDrag(card.windowAddress)
                    card.x=Qt.binding(function(){return card.displayX;});card.y=Qt.binding(function(){return card.displayY;});
                    updateTimer.restart()
                  }
                }
              }
              TapHandler {
                enabled:root.interactive
                onTapped:function(eventPoint) {
                  let onClose=eventPoint.position.y<Commons.Style.space(32)&&eventPoint.position.x>=card.width-Commons.Style.space(32)
                  if(!drag.active&&!onClose&&!root.suppressTap&&!root.resizingAddress)root.focusWindow(card.windowAddress)
                }
              }
            }
          }
        }
      }
      Keys.onEscapePressed:root.close()
      Shortcut {sequence:"Escape";onActivated:root.close()}
    }
  }
}
