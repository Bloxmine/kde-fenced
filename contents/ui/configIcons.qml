import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property int cfg_iconSize
    property alias cfg_horizontalGap: hGapSpin.value
    property alias cfg_verticalGap: vGapSpin.value
    property alias cfg_showLabels: labelsBox.checked
    property alias cfg_labelLines: linesSpin.value
    property alias cfg_spreadIcons: spreadBox.checked
    property alias cfg_iconAlignment: alignCombo.currentIndex

    readonly property var sizes: [16, 22, 32, 48, 64, 96, 128, 192, 256]

    function nearestSizeIndex(v) {
        let best = 0
        for (let i = 1; i < sizes.length; ++i)
            if (Math.abs(sizes[i] - v) < Math.abs(sizes[best] - v)) best = i
        return best
    }

    Kirigami.FormLayout {
        RowLayout {
            Kirigami.FormData.label: i18n("Icon size:")
            QQC2.Slider {
                from: 0; to: sizes.length - 1; stepSize: 1
                snapMode: QQC2.Slider.SnapAlways
                value: nearestSizeIndex(cfg_iconSize)
                onMoved: cfg_iconSize = sizes[value]
            }
            QQC2.Label { text: i18n("%1 px", cfg_iconSize) }
        }
        QQC2.Label {
            font: Kirigami.Theme.smallFont
            opacity: 0.75
            text: i18n("Tip: hold Ctrl and scroll over a fence to resize its icons.")
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.SpinBox {
            id: hGapSpin
            Kirigami.FormData.label: i18n("Horizontal gap:")
            from: 0; to: 96
            textFromValue: (v, locale) => i18n("%1 px", v)
            valueFromText: (t, locale) => parseInt(t)
        }
        QQC2.SpinBox {
            id: vGapSpin
            Kirigami.FormData.label: i18n("Vertical gap:")
            from: 0; to: 96
            textFromValue: (v, locale) => i18n("%1 px", v)
            valueFromText: (t, locale) => parseInt(t)
        }
        QQC2.CheckBox {
            id: spreadBox
            Kirigami.FormData.label: i18n("Layout:")
            text: i18n("Spread icons across the full width")
        }
        QQC2.ComboBox {
            id: alignCombo
            Kirigami.FormData.label: i18n("Alignment:")
            enabled: !spreadBox.checked
            model: [i18n("Left"), i18n("Centre")]
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.CheckBox {
            id: labelsBox
            Kirigami.FormData.label: i18n("Labels:")
            text: i18n("Show names under icons")
        }
        QQC2.SpinBox {
            id: linesSpin
            Kirigami.FormData.label: i18n("Lines of text:")
            enabled: labelsBox.checked
            from: 1; to: 5
        }
    }
}
