import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.kquickcontrols as KQuickControls

KCM.SimpleKCM {
    property alias cfg_backgroundStyle: styleCombo.currentIndex
    property alias cfg_backgroundColor: colorButton.color
    property alias cfg_backgroundOpacity: opacitySlider.value
    property alias cfg_cornerRadius: radiusSpin.value
    property alias cfg_showBorder: borderBox.checked
    property alias cfg_showTitleBar: titleBarBox.checked
    property alias cfg_titleAlignment: titleAlignCombo.currentIndex
    property alias cfg_titleSize: titleSizeCombo.currentIndex
    property alias cfg_showCountRolledUp: countBox.checked
    property alias cfg_textShadow: shadowBox.checked

    readonly property bool flatStyle: styleCombo.currentIndex === 2 || styleCombo.currentIndex === 3

    Kirigami.FormLayout {
        QQC2.ComboBox {
            id: styleCombo
            Kirigami.FormData.label: i18n("Background:")
            model: [
                i18n("Plasma style"),
                i18n("Plasma style, translucent"),
                i18n("Colour scheme"),
                i18n("Custom colour"),
                i18n("None"),
            ]
        }
        QQC2.Label {
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            opacity: 0.75
            text: [
                i18n("Uses the background of your Plasma style, like other widgets."),
                i18n("Uses the translucent background of your Plasma style."),
                i18n("A flat box in the colours of your colour scheme."),
                i18n("A flat box in a colour you choose."),
                i18n("Only the title bar is drawn; icons sit directly on the wallpaper."),
            ][styleCombo.currentIndex] ?? ""
        }

        KQuickControls.ColorButton {
            id: colorButton
            Kirigami.FormData.label: i18n("Colour:")
            enabled: styleCombo.currentIndex === 3
            showAlphaChannel: false
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Opacity:")
            enabled: styleCombo.currentIndex !== 4
            QQC2.Slider {
                id: opacitySlider
                from: 0; to: 100; stepSize: 5
            }
            QQC2.Label { text: i18n("%1%", Math.round(opacitySlider.value)) }
        }

        QQC2.SpinBox {
            id: radiusSpin
            Kirigami.FormData.label: i18n("Corner radius:")
            enabled: flatStyle
            from: -1; to: 40
            textFromValue: (v, locale) => v < 0 ? i18n("Theme") : i18n("%1 px", v)
            valueFromText: (t, locale) => t === i18n("Theme") ? -1 : parseInt(t)
        }

        QQC2.CheckBox {
            id: borderBox
            text: i18n("Draw a border")
            enabled: flatStyle
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.CheckBox {
            id: titleBarBox
            Kirigami.FormData.label: i18n("Title bar:")
            text: i18n("Show title bar")
        }
        QQC2.ComboBox {
            id: titleAlignCombo
            Kirigami.FormData.label: i18n("Title alignment:")
            enabled: titleBarBox.checked
            model: [i18n("Left"), i18n("Centre"), i18n("Right")]
        }
        QQC2.ComboBox {
            id: titleSizeCombo
            Kirigami.FormData.label: i18n("Title size:")
            enabled: titleBarBox.checked
            model: [i18n("Small"), i18n("Normal"), i18n("Large")]
        }
        QQC2.CheckBox {
            id: countBox
            enabled: titleBarBox.checked
            text: i18n("Show the number of icons when rolled up")
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.CheckBox {
            id: shadowBox
            Kirigami.FormData.label: i18n("Labels:")
            text: i18n("Shadow behind light text")
        }
    }
}
