import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Window 2.15

pragma Singleton

QtObject {
    function open(component, caller) {
        if (!component)
            return null

        var popup = component.createObject(
            caller ? caller.Window.window.contentItem : null
        )
        if (!popup)
            return null

        if (popup.caller === undefined)
            console.warn("Astro desktop PopupUtils: popup has no caller property")

        popup.open()
        return popup
    }

    function close(popup) {
        if (!popup)
            return

        popup.close()
        popup.destroy()
    }
}
