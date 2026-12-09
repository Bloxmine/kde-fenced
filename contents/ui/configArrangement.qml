import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_sortMode: sortCombo.currentIndex
    property alias cfg_sortDescending: descBox.checked
    property alias cfg_foldersFirst: foldersFirstBox.checked
    property var cfg_manualOrder: []

    readonly property bool manual: sortCombo.currentIndex === 3

    Kirigami.FormLayout {
        QQC2.ComboBox {
            id: sortCombo
            Kirigami.FormData.label: i18n("Arrange by:")
            model: [i18n("Name"), i18n("Type"), i18n("Date modified"), i18n("Manual")]
        }
        QQC2.CheckBox {
            id: descBox
            text: i18n("Descending")
            enabled: !manual
        }
        QQC2.CheckBox {
            id: foldersFirstBox
            text: i18n("Folders first")
            enabled: !manual
        }

        QQC2.Label {
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            opacity: 0.75
            text: i18n("Drag icons inside a fence to put them in your own order. Doing so switches the fence to Manual.")
        }

        QQC2.Button {
            Kirigami.FormData.label: i18n("Manual order:")
            text: i18n("Reset")
            icon.name: "edit-clear-history"
            enabled: (cfg_manualOrder || []).length > 0
            onClicked: cfg_manualOrder = []
        }
    }
}
