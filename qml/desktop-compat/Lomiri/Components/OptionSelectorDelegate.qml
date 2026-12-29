import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

// Desktop delegate matching the text/subText interface used by Astro's
// language selector. ItemDelegate preserves ComboBox popup selection and
// keyboard navigation behaviour.
Controls.ItemDelegate {
    id: control

    property string subText: ""

    implicitHeight: Math.max(44, contentItem.implicitHeight + topPadding + bottomPadding)

    contentItem: Column {
        spacing: 2
        width: parent ? parent.width : implicitWidth

        Text {
            width: parent.width
            text: control.text
            color: control.highlighted ? control.palette.highlightedText : control.palette.text
            font: control.font
            elide: Text.ElideRight
        }

        Text {
            width: parent.width
            visible: control.subText.length > 0 && control.subText !== " "
            text: control.subText
            textFormat: Text.RichText
            color: control.highlighted ? control.palette.highlightedText : control.palette.mid
            font.pixelSize: Math.max(10, control.font.pixelSize * 0.85)
            elide: Text.ElideRight
        }
    }
}
