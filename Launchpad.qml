pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons 1.0 as Commons
import qs.Ui 1.0 as Ui
Item {
 id:root
 property bool opened:false
 property real progress:0
 property string side:"left"
 property string screenName:""
 property string query:""
 property var apps:[]
 property var matches:[]
 property int selected:0
 readonly property color foreground:Commons.Color.foreground
 readonly property var activeScreen:{let screens=Quickshell.screens;for(let i=0;i<screens.length;i++)if(screens[i].name===screenName)return screens[i];return screens.length?screens[0]:null;}
 Commons.Translations {id:strings;directory:Qt.resolvedUrl("i18n")}
 function indexApps(){
  let entries=(DesktopEntries.applications&&DesktopEntries.applications.values)||[]
  apps=entries.filter(function(entry){return entry&&!entry.noDisplay&&String(entry.name||"").length>0;}).slice(0,4096)
  filterApps()
 }
 function filterApps(){
  let needle=query.trim().toLocaleLowerCase()
  matches=apps.filter(function(entry){return !needle||(String(entry.name||"")+" "+String(entry.genericName||"")).toLocaleLowerCase().indexOf(needle)>=0;}).sort(function(a,b){return String(a.name).localeCompare(String(b.name));}).slice(0,120)
  selected=Math.min(selected,Math.max(0,matches.length-1))
 }
 function dismiss(resetViewport){
  opened=false;progress=0;query=""
  if(resetViewport!==false)Hyprland.dispatch("function() if hl.plugin.glide then hl.plugin.glide.close_edge() end end")
 }
 function reveal(edge,amount,monitor){
  if(!enabled||edge==="closed"||amount<=0){dismiss(false);return;}
  if(edge!=="left"&&edge!=="right")return
  if(!opened){query="";selected=0;indexApps();}
  side=edge;screenName=monitor;opened=true;progress=Math.max(0,Math.min(1,amount))
 }
 function launch(entry){
  if(!entry)return
  dismiss(true)
  // DesktopEntry owns its Exec field, field-code expansion and terminal policy.
  if(typeof entry.execute==="function")entry.execute()
 }
 onQueryChanged:{selected=0;filterApps();}
 onEnabledChanged:if(!enabled)dismiss(true)
 Connections {target:DesktopEntries.applications;function onValuesChanged(){if(root.opened)root.indexApps();}}
 Connections {
  target:Hyprland
  function onRawEvent(event){if(event&&String(event.name)==="glidescroll"){let parts=String(event.data||"").split(",");root.reveal(parts[0],Number(parts[1])/1000,parts[2]||"");}}
 }
 PanelWindow {
  id:panel;screen:root.activeScreen;visible:root.activeScreen!==null;color:"transparent"
  anchors {top:true;bottom:true;left:true;right:true}
  exclusiveZone:0;exclusionMode:ExclusionMode.Ignore
  WlrLayershell.namespace:"glide-launchpad";WlrLayershell.layer:WlrLayer.Bottom
  WlrLayershell.keyboardFocus:root.opened?WlrKeyboardFocus.OnDemand:WlrKeyboardFocus.None
  mask:Region {item:root.opened?card:null}
  Rectangle {
   id:card
   width:Math.round(panel.width*0.4);height:panel.height
   x:(root.side==="left"?0:panel.width-width)+(1-root.progress)*(root.side==="left"?-width:width)
   opacity:root.opened?root.progress:0
   color:Qt.alpha(Commons.Color.background,0.84)
   border.width:1;border.color:Qt.alpha(root.foreground,0.15)
   Behavior on x {NumberAnimation {duration:Commons.Style.duration(60);easing.type:Easing.OutCubic}}
   Behavior on opacity {NumberAnimation {duration:Commons.Style.duration(100)}}
   ColumnLayout {
    anchors.fill:parent;anchors.margins:Commons.Style.space(24);spacing:Commons.Style.space(18)
    RowLayout {
     Layout.fillWidth:true
     Text {textFormat:Text.PlainText;text:strings.t("launcher");color:root.foreground;font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.heading;Layout.fillWidth:true}
     Ui.Button {text:"×";onClicked:root.dismiss(true);Accessible.name:strings.t("closeLauncher")}
    }
    Rectangle {
     Layout.fillWidth:true;implicitHeight:Commons.Style.space(40);radius:Commons.Style.cornerRadius
     color:Qt.alpha(root.foreground,0.07);border.color:search.activeFocus?Commons.Color.accent:Qt.alpha(root.foreground,0.15)
     Text {anchors.left:parent.left;anchors.leftMargin:Commons.Style.space(12);anchors.verticalCenter:parent.verticalCenter;textFormat:Text.PlainText;text:strings.t("search");visible:!root.query;color:Qt.alpha(root.foreground,0.5);font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.body}
     TextInput {
      id:search;anchors.fill:parent;anchors.margins:Commons.Style.space(12);text:root.query;color:root.foreground;clip:true;selectByMouse:true
      font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.body
      onTextEdited:root.query=text
      Keys.onEscapePressed:root.dismiss(true)
      Keys.onReturnPressed:root.launch(root.matches[root.selected])
      Keys.onRightPressed:root.selected=Math.min(root.matches.length-1,root.selected+1)
      Keys.onLeftPressed:root.selected=Math.max(0,root.selected-1)
      Keys.onDownPressed:root.selected=Math.min(root.matches.length-1,root.selected+grid.columns)
      Keys.onUpPressed:root.selected=Math.max(0,root.selected-grid.columns)
     }
    }
    Flickable {
     id:scroll;Layout.fillWidth:true;Layout.fillHeight:true;clip:true;contentHeight:grid.implicitHeight;boundsBehavior:Flickable.StopAtBounds
     GridLayout {
      id:grid;width:parent.width;columns:Math.max(2,Math.floor(width/Commons.Style.space(110)));columnSpacing:Commons.Style.space(8);rowSpacing:Commons.Style.space(12)
      Repeater {
       model:root.matches
       delegate:Rectangle {
        id:app;required property var modelData;required property int index
        Layout.fillWidth:true;Layout.preferredHeight:Commons.Style.space(98);Layout.preferredWidth:Commons.Style.space(100)
        color:mouse.containsMouse||index===root.selected?Qt.alpha(Commons.Color.accent,0.14):"transparent";radius:Commons.Style.cornerRadius
        ColumnLayout {
         anchors.fill:parent;anchors.margins:Commons.Style.space(8);spacing:Commons.Style.space(6)
         Image {Layout.alignment:Qt.AlignHCenter;Layout.preferredWidth:Commons.Style.space(40);Layout.preferredHeight:Commons.Style.space(40);source:Quickshell.iconPath(String(app.modelData.icon||"application-x-executable"),true);sourceSize:Qt.size(80,80);fillMode:Image.PreserveAspectFit}
         Text {Layout.fillWidth:true;horizontalAlignment:Text.AlignHCenter;maximumLineCount:2;wrapMode:Text.WordWrap;elide:Text.ElideRight;textFormat:Text.PlainText;text:String(app.modelData.name||"").slice(0,128);color:root.foreground;font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.caption}
        }
        MouseArea {id:mouse;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:root.launch(app.modelData)}
       }
      }
     }
     Text {anchors.centerIn:parent;visible:root.matches.length===0;textFormat:Text.PlainText;text:strings.t("emptyApps");color:root.foreground;font.family:Commons.Style.font.family;font.pixelSize:Commons.Style.font.body}
    }
   }
  }
 }
}
