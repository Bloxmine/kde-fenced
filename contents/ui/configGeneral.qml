import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_title: titleField.text
    property alias cfg_folderName: folderField.text
    property alias cfg_locked: lockedBox.checked
    property alias cfg_clickMode: clickCombo.currentIndex
    property alias cfg_hoverUnroll: hoverUnrollBox.checked

    Kirigami.FormLayout {
        QQC2.TextField {
            id: titleField
            Kirigami.FormData.label: i18n("Title:")
        }

        QQC2.ComboBox {
            id: clickCombo
            Kirigami.FormData.label: i18n("Open icons with:")
            model: [i18n("System setting"), i18n("Single click"), i18n("Double click")]
        }

        QQC2.CheckBox {
            id: hoverUnrollBox
            Kirigami.FormData.label: i18n("When rolled up:")
            text: i18n("Unroll while the pointer is over the fence")
        }

        QQC2.CheckBox {
            id: lockedBox
            Kirigami.FormData.label: i18n("Lock:")
            text: i18n("Prevent adding, removing and rearranging icons")
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.TextField {
            id: folderField
            Kirigami.FormData.label: i18n("Storage folder:")
            validator: RegularExpressionValidator { regularExpression: /[^\/]+/ }
        }
        QQC2.Label {
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            opacity: 0.75
            text: i18n("Icons in this fence are kept in ~/Desktop/.fences/<folder>, which hides them from the desktop. To bring back a removed fence, add a new one and enter its old folder name here.")
        }
    }
}
