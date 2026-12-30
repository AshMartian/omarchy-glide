pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons 1.0 as Commons
import qs.Ui 1.0 as Ui
import "Preferences.js" as Preferences
Item {
 id:root
 property bool opened:false
 property bool needsSetup:false
 property bool loaded:false
 property var preferences:Preferences.settings({})
 readonly property string preferencesPath:Quickshell.env("GLIDE_SETTINGS")||Quickshell.env("HOME")+"/.config/omarchy/plugin-settings/io.github.ashmartian.glide.json"
 Commons.Translations {id:strings;directory:Qt.resolvedUrl("i18n")}
 function update(key,value){if(!loaded)return;let next=Preferences.settings(preferences);next[key]=value;preferences=Preferences.settings(next);file.setText(JSON.stringify(preferences,null,2)+"\n");}
 FileView {
  id:file;path:root.preferencesPath;watchChanges:true;atomicWrites:true;printErrors:false
  onLoaded:{root.preferences=Preferences.parseSettings(text());root.loaded=true;}
  onLoadFailed:{root.preferences=Preferences.settings({});root.loaded=true;}
  onFileChanged:reload()
 }
 PanelWindow {
  visible:root.opened
  implicitWidth:Commons.Style.space(500);implicitHeight:Math.min(Commons.Style.space(root.needsSetup?800:740),screen?screen.height-Commons.Style.space(60):600)
  color:"transparent";exclusionMode:ExclusionMode.Ignore
  WlrLayershell.namespace:"glide-settings";WlrLayershell.layer:WlrLayer.Overlay
  WlrLayershell.keyboardFocus:root.opened?WlrKeyboardFocus.Exclusive:WlrKeyboardFocus.None
  Rectangle {
   anchors.fill:parent;radius:Commons.Style.cornerRadius
   color:Commons.Color.background;border.color:Qt.alpha(Commons.Color.foreground,0.2)
   Flickable {
    anchors.fill:parent;anchors.margins:Commons.Style.space(24);contentHeight:column.implicitHeight;clip:true;boundsBehavior:Flickable.StopAtBounds
   ColumnLayout {
    id:column;width:parent.width;spacing:Commons.Style.space(14)
    RowLayout {
     Layout.fillWidth:true
     Text {Layout.fillWidth:true;textFormat:Text.PlainText;text:strings.t("settings");font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.heading;color:Commons.Color.foreground}
     Ui.Button {text:"×";onClicked:root.opened=false}
    }
    Text {visible:root.needsSetup;Layout.fillWidth:true;wrapMode:Text.WordWrap;textFormat:Text.PlainText;text:strings.t("setup");font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.body;color:Commons.Color.foreground}
    Text {visible:root.needsSetup;Layout.fillWidth:true;wrapMode:Text.WrapAnywhere;textFormat:Text.PlainText;text:"bash ~/.config/omarchy/plugins/io.github.ashmartian.glide/setup.sh --configure";font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.caption;color:Commons.Color.accent}
    Repeater {
     model:[
      {key:"overviewEnabled",label:"overviewEnabled",kind:"boolean"},
      {key:"fourFingerEnabled",label:"scrollEnabled",kind:"boolean"},
      {key:"fourFingerSensitivity",label:"sensitivity",kind:"number",low:10,high:200},
      {key:"fourFingerReverse",label:"reverse",kind:"boolean"},
      {key:"fourFingerInertia",label:"momentum",kind:"boolean"},
      {key:"fourFingerMomentum",label:"momentumStrength",kind:"number",low:0,high:100},
      {key:"fullscreenThreshold",label:"fullscreenThreshold",kind:"number",low:60,high:240,suffix:" px"},
      {key:"closeSensitivity",label:"closeSensitivity",kind:"number",low:20,high:100},
      {key:"edgeLaunchpad",label:"edgeLaunchpad",kind:"boolean"},
      {key:"barEnabled",label:"barEnabled",kind:"boolean"},
      {key:"barReverse",label:"barReverse",kind:"boolean"},
      {key:"barSensitivity",label:"barSensitivity",kind:"number",low:25,high:300},
      {key:"barRepeatDelay",label:"barRepeatDelay",kind:"number",low:80,high:600,suffix:" ms"},
      {key:"barWidth",label:"barWidth",kind:"number",low:80,high:400,suffix:" px"}
     ]
     delegate:RowLayout {
      id:settingRow
      required property var modelData
      Layout.fillWidth:true;spacing:Commons.Style.space(14)
      Text {Layout.fillWidth:true;textFormat:Text.PlainText;text:strings.t(settingRow.modelData.label);font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.body;color:Commons.Color.foreground}
      Ui.ToggleSwitch {visible:settingRow.modelData.kind==="boolean";checked:root.preferences[settingRow.modelData.key]===true;onToggled:root.update(settingRow.modelData.key,!checked)}
      Ui.PanelSlider {
       id:slider;visible:settingRow.modelData.kind==="number";Layout.preferredWidth:Commons.Style.space(145)
       minimum:settingRow.modelData.low||0;maximum:settingRow.modelData.high||100;step:5
       value:Number(root.preferences[settingRow.modelData.key])
       fillColor:Commons.Color.accent;knobColor:Commons.Color.foreground
       onReleased:function(value){root.update(settingRow.modelData.key,value);}
      }
      Text {visible:settingRow.modelData.kind==="number";textFormat:Text.PlainText;text:Commons.I18n.formatNumber(Math.round(slider.liveValue))+(settingRow.modelData.suffix||"%");font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.caption;color:Commons.Color.foreground}
     }
    }
    Text {Layout.fillWidth:true;wrapMode:Text.WordWrap;textFormat:Text.PlainText;text:strings.t("applyNext");font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.caption;color:Commons.Color.foreground;opacity:0.65}
   }
   }
   Shortcut {sequence:"Escape";onActivated:root.opened=false}
  }
 }
}
