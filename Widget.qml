pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons 1.0 as Commons
import qs.Ui 1.0 as Ui
import "Preferences.js" as Preferences
import "BarNavigation.js" as Navigation
Ui.BarWidget {
 id:root
 moduleName:"io.github.ashmartian.glide"
 property var preferences:Preferences.settings({})
 property real pending:0
 property double lastStep:0
 property string lastDirection:""
 property bool scrollVisible:false
 readonly property color foreground:bar?bar.foreground:Commons.Color.foreground
 implicitWidth:vertical?button.implicitWidth:Commons.Style.space(preferences.barEnabled?preferences.barWidth:34)
 implicitHeight:vertical&&preferences.barEnabled?Commons.Style.space(preferences.barWidth):button.implicitHeight
 Commons.Translations {id:strings;directory:Qt.resolvedUrl("i18n")}
 FileView {
  path:Quickshell.env("GLIDE_SETTINGS")||Quickshell.env("HOME")+"/.config/omarchy/plugin-settings/io.github.ashmartian.glide.json"
  watchChanges:true;printErrors:false
  onLoaded:{root.preferences=Preferences.parseSettings(text());root.pending=0;root.lastDirection="";root.lastStep=0;}
  onLoadFailed:root.preferences=Preferences.settings({})
  onFileChanged:reload()
 }
 Ui.WidgetButton {
  id:button;anchors.fill:parent;bar:root.bar
  text:"▦";tooltipText:strings.t("widget")
  onPressed:function(mouseButton){Quickshell.execDetached(["omarchy-shell","-q","glide",mouseButton===Qt.RightButton?"settings":"toggle"]);}
 }
 Rectangle {
  anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;anchors.bottomMargin:Commons.Style.space(2)
  width:Math.max(Commons.Style.space(24),parent.width-Commons.Style.space(28));height:Commons.Style.space(2)
  radius:height/2;color:root.foreground;opacity:root.scrollVisible?0.55:0.08
  visible:root.preferences.barEnabled&&!root.vertical
  Behavior on opacity {NumberAnimation {duration:Commons.Style.duration(120)}}
 }
 WheelHandler {
  target:null
  onWheel:function(event){
   if(!root.preferences.barEnabled){event.accepted=false;return;}
   if(event.phase===Qt.ScrollMomentum||event.phase===Qt.ScrollEnd){root.pending=0;event.accepted=true;return;}
   let x=event.pixelDelta.x||event.angleDelta.x/3
   let y=event.pixelDelta.y||event.angleDelta.y/3
   if(x===0&&y===0){event.accepted=false;return;}
   let now=Date.now()
   let result=Navigation.configuredStep(root.pending,x,y,root.lastStep,root.lastDirection,now,root.preferences)
   root.pending=result.pending;root.scrollVisible=true;idle.restart()
   if(result.direction){root.lastStep=now;root.lastDirection=result.direction;Hyprland.dispatch("(o.glide_bar_step and o.glide_bar_step('"+result.direction+"') or function() end)");}
   event.accepted=true
  }
 }
 Timer {id:idle;interval:650;onTriggered:{root.scrollVisible=false;root.pending=0;}}
}
