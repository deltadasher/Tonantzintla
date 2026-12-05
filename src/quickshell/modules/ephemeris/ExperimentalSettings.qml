import QtQuick
import QtQuick.Layouts
import "../.."
import "../../components"
import "../../services"

ColumnLayout {
    id: root
    spacing: Theme.spaceMd

    property bool confirmingDirectionalCursor: false
    readonly property var cursor: ExperimentalFeatures.directionalCursor
    readonly property bool busy: ExperimentalFeatures.busy
    readonly property string status: {
        switch (ExperimentalFeatures.pendingAction) {
        case "status": return "Checking compatibility…";
        case "enable": return "Preparing for next login…";
        case "disable": return "Undoing preparation…";
        }
        if (cursor.prepared)
            return cursor.active ? "Active" : "Ready for next login";
        if (cursor.requested)
            return "Preparation needs attention";
        if (cursor.active)
            return "Off after next login";
        return cursor.supported ? "Off" : "Unavailable";
    }

    Component.onCompleted: ExperimentalFeatures.refresh()

    SettingToggle {
        id: directionalCursorSwitch
        objectName: "directionalCursorSwitch"
        Layout.fillWidth: true
        label: "Directional cursor"
        detail: "Ease the default arrow toward the direction of mouse movement."
        enabled: !root.busy && !root.confirmingDirectionalCursor
            && (root.cursor.supported || root.cursor.requested)
        checked: root.cursor.requested
        onToggled: {
            if (checked)
                ExperimentalFeatures.undoDirectionalCursor();
            else {
                root.confirmingDirectionalCursor = true;
                Qt.callLater(function() { cancelPreparation.forceActiveFocus(); });
            }
        }
    }

    Text {
        Layout.fillWidth: true
        text: root.status
        color: root.cursor.prepared ? Theme.accent : Theme.moon
        font.family: Theme.fontText
        font.pixelSize: Theme.textCaption
        font.weight: Font.DemiBold
        Accessible.role: Accessible.StaticText
    }

    Text {
        Layout.fillWidth: true
        text: "Requires Niri 26.04 started by its systemd user service. App-drawn, text, and resize cursors keep their usual appearance."
        wrapMode: Text.Wrap
        color: Theme.muted
        font.family: Theme.fontText
        font.pixelSize: Theme.textCaption
    }

    RowLayout {
        Layout.fillWidth: true
        visible: ExperimentalFeatures.error.length > 0 || root.cursor.message.length > 0
        spacing: Theme.spaceMd

        Text {
            Layout.fillWidth: true
            text: ExperimentalFeatures.error || root.cursor.message
            wrapMode: Text.Wrap
            color: ExperimentalFeatures.error.length > 0 ? Theme.danger : Theme.muted
            font.family: Theme.fontText
            font.pixelSize: Theme.textCaption
        }

        ActionButton {
            text: "Refresh"
            enabled: !root.busy
            onClicked: ExperimentalFeatures.refresh()
        }
    }

    Rectangle {
        visible: root.confirmingDirectionalCursor
        Keys.onEscapePressed: cancelPreparation.cancel()
        Layout.fillWidth: true
        implicitHeight: confirmation.implicitHeight + 2 * Theme.spaceLg
        radius: Theme.radiusMedium
        color: Theme.controlRest
        border.color: Theme.surfaceBorder
        border.width: 1

        ColumnLayout {
            id: confirmation
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.spaceLg
            spacing: Theme.spaceMd

            Text {
                Layout.fillWidth: true
                text: "Prepare directional cursor"
                color: Theme.moon
                font.family: Theme.fontText
                font.pixelSize: Theme.textBody
                font.weight: Font.DemiBold
            }

            Text {
                Layout.fillWidth: true
                text: "Tonantzintla will prepare a patched Niri for your user account. The first build may download source and take a few minutes. Your next Niri login will use it. You can undo preparation here."
                wrapMode: Text.Wrap
                color: Theme.muted
                font.family: Theme.fontText
                font.pixelSize: Theme.textCaption
            }

            Flow {
                Layout.fillWidth: true
                spacing: Theme.spaceSm

                ActionButton {
                    id: cancelPreparation
                    objectName: "cancelDirectionalCursor"
                    text: "Cancel"
                    function cancel() {
                        root.confirmingDirectionalCursor = false;
                        directionalCursorSwitch.forceActiveFocus();
                    }
                    onClicked: cancel()
                }
                ActionButton {
                    objectName: "prepareDirectionalCursor"
                    text: "Prepare for next login"
                    selected: true
                    onClicked: {
                        root.confirmingDirectionalCursor = false;
                        ExperimentalFeatures.prepareDirectionalCursor();
                    }
                }
            }
        }
    }
}
