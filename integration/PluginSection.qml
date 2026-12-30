pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons 1.0 as Commons
import qs.Ui 1.0 as Ui
ColumnLayout {
 id:root
 required property string filePath
 required property string fileName
 property var theme:null
 property string category:"pointer"
 property var descriptor:({})
 property var values:({})
 property bool loaded:false
 readonly property bool eligible:descriptor.id===fileName.replace(/\.json$/,"")&&/^[a-z0-9][a-z0-9.-]+$/.test(descriptor.id||"")&&descriptor.category===category
 readonly property var entries:Array.isArray(descriptor.schema)?descriptor.schema.filter(function(row){return row&&/^[A-Za-z][A-Za-z0-9]*$/.test(row.key||"")&&(row.type==="boolean"||row.type==="integer");}).slice(0,32):[]
 readonly property string prefsDir:Quickshell.env("OMARCHY_PLUGIN_SETTINGS_DIR")||Quickshell.env("HOME")+"/.config/omarchy/plugin-settings"
 readonly property color foreground:theme?theme.foreground:Commons.Color.foreground
 readonly property string fontFamily:theme?theme.fontFamily:Commons.Style.font.family
 Layout.fillWidth:true
 visible:eligible
 spacing:Commons.Style.space(8)
 FileView {
  path:root.filePath;watchChanges:true;printErrors:false
  onLoaded:{try{let raw=text();root.descriptor=raw.length<=65536?JSON.parse(raw):({});}catch(error){root.descriptor=({});}}
  onFileChanged:reload()
 }
 FileView {
  id:prefs;path:root.eligible?root.prefsDir+"/"+root.descriptor.id+".json":""
  atomicWrites:true;watchChanges:true;printErrors:false
  onLoaded:{try{let data=JSON.parse(text());root.values=data&&typeof data==="object"&&!Array.isArray(data)?data:({});}catch(error){root.values=({});}root.loaded=true;}
  onLoadFailed:{root.values=({});root.loaded=true;}
  onFileChanged:reload()
 }
 function value(row){let value=values[row.key];return value===undefined?row.defaultValue:value;}
 function update(row,value){
  if(!eligible||!loaded)return
  let next={};for(let key in values)next[key]=values[key]
  if(row.type==="integer"&&!isFinite(Number(value)))return
  next[row.key]=row.type==="boolean"?value===true:Math.round(Math.max(Number(row.min)||0,Math.min(Number(row.max)||100,Number(value))))
  values=next;prefs.setText(JSON.stringify(next,null,2)+"\n")
 }
 Text {Layout.fillWidth:true;textFormat:Text.PlainText;text:String(root.descriptor.name||"").slice(0,128);color:root.foreground;font.family:root.fontFamily;font.pixelSize:root.theme?root.theme.heading:Commons.Style.font.heading;font.bold:true}
 Rectangle {
  Layout.fillWidth:true
  implicitHeight:rows.implicitHeight+Commons.Style.space(24)
  radius:Commons.Style.cornerRadius
  color:root.theme?root.theme.surface:Qt.alpha(Commons.Color.foreground,0.05)
  border.color:root.theme?root.theme.border:Qt.alpha(Commons.Color.foreground,0.15)
  ColumnLayout {
   id:rows;anchors.fill:parent;anchors.margins:Commons.Style.space(12);spacing:Commons.Style.space(14)
   Repeater {
    model:root.entries
    delegate:RowLayout {
     id:row
     required property var modelData
     objectName:"plugin-setting-"+modelData.key
     Layout.fillWidth:true
     Text {Layout.fillWidth:true;wrapMode:Text.WordWrap;textFormat:Text.PlainText;text:String(row.modelData.label||row.modelData.key).slice(0,256);color:root.foreground;font.family:root.fontFamily;font.pixelSize:root.theme?root.theme.body:Commons.Style.font.body}
     Ui.ToggleSwitch {objectName:row.modelData.key+"-toggle";Accessible.name:String(row.modelData.label||row.modelData.key);visible:row.modelData.type==="boolean";checked:root.value(row.modelData)===true;onToggled:root.update(row.modelData,!checked)}
     Ui.PanelSlider {
      id:slider;objectName:row.modelData.key+"-slider";Accessible.name:String(row.modelData.label||row.modelData.key);visible:row.modelData.type==="integer";Layout.preferredWidth:Commons.Style.space(145)
      minimum:Number(row.modelData.min)||0;maximum:Number(row.modelData.max)||100;step:Number(row.modelData.step)||1;integer:true
      value:Number(root.value(row.modelData))
      fillColor:Commons.Color.accent;knobColor:root.foreground
      onReleased:function(value){root.update(row.modelData,value);}
     }
     Text {visible:row.modelData.type==="integer";textFormat:Text.PlainText;text:Commons.I18n.formatNumber(Math.round(slider.liveValue))+String(row.modelData.suffix||"");color:root.foreground;font.family:root.fontFamily;font.pixelSize:root.theme?root.theme.small:Commons.Style.font.caption}
    }
   }
  }
 }
}
