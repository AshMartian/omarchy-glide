pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import Quickshell
ColumnLayout {
 id:root
 property var theme:null
 property string category:"pointer"
 Layout.fillWidth:true
 FolderListModel {
  id:sections
  folder:"file://"+(Quickshell.env("OMARCHY_SETTINGS_SECTIONS_DIR")||Quickshell.env("HOME")+"/.config/omarchy/settings-sections.d")
  nameFilters:["*.json"];showDirs:false;sortField:FolderListModel.Name
 }
 Repeater {
  model:sections
  delegate:PluginSection {theme:root.theme;category:root.category}
 }
}
