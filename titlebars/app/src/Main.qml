import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
ApplicationWindow {
 width: 900; height: 760; visible: true; title: qsTr("Заголовки окон")
 Material.theme: Material.Dark; Material.accent: Material.Teal
 ColumnLayout { anchors.fill: parent; anchors.margins: 20; spacing: 10
  Label { text: qsTr("Полосы заголовков в тайлинге"); font.pixelSize: 23 }
  Label { text: qsTr("Нажмите «Указать приложение» и кликните по нужному окну — полоса у него включится или выключится. Вторая галочка в списке — закрытие окна по Backspace."); wrapMode: Text.WordWrap; Layout.fillWidth: true }
  RowLayout { Layout.fillWidth: true; spacing: 10
   TextField { id: search; placeholderText: qsTr("Поиск приложений"); Layout.fillWidth: true }
   Button { text: backend.picking ? qsTr("Ткни в окно… (отмена)") : qsTr("Указать приложение"); highlighted: backend.picking
    onClicked: backend.pick()
    ToolTip.visible: hovered; ToolTip.text: qsTr("Полоса включится или выключится у класса окна, по которому кликнете") }
   Button { text: qsTr("Определить классы"); onClicked: backend.detect()
    ToolTip.visible: hovered; ToolTip.text: qsTr("Прочитать классы окон у запущенных приложений") }
  }
  RowLayout { Layout.fillWidth: true; spacing: 12
   Label { text: qsTr("Полоса"); Layout.preferredWidth: 74; font.pixelSize: 12; opacity: .6 }
   Label { text: qsTr("Backspace"); Layout.preferredWidth: 96; font.pixelSize: 12; opacity: .6 }
   Label { text: qsTr("Приложение"); Layout.fillWidth: true; font.pixelSize: 12; opacity: .6 }
  }
  ListView { id: list; Layout.fillWidth: true; Layout.fillHeight: true; clip: true; model: backend.apps
   ScrollBar.vertical: ScrollBar {}
   delegate: Item { required property var modelData; required property int index; width: ListView.view.width; height: visible ? 62 : 0
    visible: search.text.length === 0 || modelData.name.toLowerCase().includes(search.text.toLowerCase())
    RowLayout { anchors.fill: parent; spacing: 12
     CheckBox { Layout.preferredWidth: 74; Layout.alignment: Qt.AlignVCenter; checked: modelData.checked; onClicked: backend.setChecked(index,checked)
      ToolTip.visible: hovered; ToolTip.text: qsTr("Полоса с кнопками") }
     CheckBox { Layout.preferredWidth: 96; Layout.alignment: Qt.AlignVCenter; checked: modelData.backspace; onClicked: backend.setBackspace(index,checked)
      ToolTip.visible: hovered; ToolTip.text: qsTr("Закрывать окно по Backspace") }
     ColumnLayout { Layout.fillWidth: true; spacing: 0
      Label { text: modelData.name; elide: Text.ElideRight; Layout.fillWidth: true }
      Label { text: modelData.className ? (modelData.guessed ? qsTr("≈ %1 (не проверено)").arg(modelData.className) : modelData.className) : qsTr("Класс окна не задан")
       opacity: .65; elide: Text.ElideRight; Layout.fillWidth: true }
     }
     Button { text: qsTr("Выбрать окно"); onClicked: { picker.appIndex=index; backend.refreshWindows(); picker.open() } }
    }
   }
  }
  Label { text: qsTr("Backspace закрывает окно приложения из второй колонки и остаётся обычной клавишей во всех остальных окнах."); wrapMode: Text.WordWrap; Layout.fillWidth: true; font.pixelSize: 12; opacity: .55 }
  Label { text: backend.message; color: "#ffb4ab"; wrapMode: Text.WordWrap; Layout.fillWidth: true; visible: text.length>0 }
  Button { text: qsTr("Применить"); Layout.alignment: Qt.AlignRight; onClicked: backend.apply() }
 }
 Dialog { id: picker; property int appIndex: -1; title: qsTr("Выберите открытое окно"); modal: true; anchors.centerIn: parent; width: Math.min(parent.width-40,600); height: Math.min(parent.height-40,500); standardButtons: Dialog.Cancel
  ListView { anchors.fill: parent; clip: true; model: backend.windows; delegate: ItemDelegate { required property var modelData; required property int index; width: ListView.view.width; text: modelData.label; onClicked: {backend.setWindow(picker.appIndex,index);picker.close()} } }
 }
}
