pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg
import org.kde.kcmutils as KCM
import org.kde.plasma.workspace.dbus as DBus

// Settings page: switch the whole theme to a planet with one click, and choose what
// this launcher shows at its center.
KCM.SimpleKCM {
    id: page

    property string cfg_planet
    property string cfg_planetDefault

    readonly property var planets: [{"id": "mercury", "name": "Mercury", "size": 0.84, "glow": "#d1c4b2"}, {"id": "venus", "name": "Venus", "size": 0.96, "glow": "#ffdb8f"}, {"id": "earth", "name": "Earth", "size": 1.0, "glow": "#6bb2ff"}, {"id": "mars", "name": "Mars", "size": 0.88, "glow": "#fa9e6b"}, {"id": "jupiter", "name": "Jupiter", "size": 1.08, "glow": "#facc99"}, {"id": "saturn", "name": "Saturn", "size": 0.84, "glow": "#fce09e"}, {"id": "uranus", "name": "Uranus", "size": 1.0, "glow": "#9ef5ff"}, {"id": "neptune", "name": "Neptune", "size": 0.98, "glow": "#669eff"}]
    // The Plasma Style says which planet the theme wears and whose colors are in use,
    // and says so again whenever it is reloaded. That makes it the confirmation that a
    // switch really happened, rather than this page assuming its request worked.
    KSvg.Svg {
        id: planetMarker
        imagePath: "widgets/tonantzintla-planet"
        property int revision: 0
        onRepaintNeeded: revision += 1
        onImagePathChanged: revision += 1
    }
    // One more look shortly after loading, in case the style was not ready for the first.
    Timer {
        interval: 1500
        running: true
        onTriggered: planetMarker.revision += 1
    }
    function stylePlanet(revision) {
        for (let i = 0; i < planets.length; i++) {
            if (planetMarker.hasElement("planet-" + planets[i].id)) return planets[i].id;
        }
        return planets[6].id;
    }
    // "default" for Tonantzintla's own colors, a planet's id, or "" under another Plasma Style.
    function styleColors(revision) {
        if (planetMarker.hasElement("colors-default")) return "default";
        for (let i = 0; i < planets.length; i++) {
            if (planetMarker.hasElement("colors-" + planets[i].id)) return planets[i].id;
        }
        return "";
    }
    readonly property string themePlanet: stylePlanet(planetMarker.revision)
    readonly property string themeColors: styleColors(planetMarker.revision)

    readonly property var themeChoices: [{ "id": "default", "name": "Tonantzintla" }].concat(planets)
    readonly property var launcherChoices: [{ "id": "theme", "name": "Follow the theme" }].concat(planets)

    function planetName(planetId) {
        for (let i = 0; i < themeChoices.length; i++) {
            if (themeChoices[i].id === planetId) return themeChoices[i].name;
        }
        return "";
    }

    // Switching the theme is the helper's work. This page never runs a command: it asks
    // the user's systemd to start one fixed unit, named after a planet from the table
    // above, and the helper refuses any name it does not know.
    readonly property string switchUnit: "tonantzintla-planet@"
    property bool probed: false
    property bool canSwitch: false
    property string pendingColors: ""
    property string failedColors: ""

    function systemd(member, unit, extra, resolve, reject) {
        DBus.SessionBus.asyncCall({
            "service": "org.freedesktop.systemd1",
            "path": "/org/freedesktop/systemd1",
            "iface": "org.freedesktop.systemd1.Manager",
            "member": member,
            "arguments": [new DBus.string(unit)].concat(extra)
        }, resolve, reject);
    }
    function switchTheme(planetId) {
        if (!canSwitch || pendingColors !== "" || planetId === themeColors) return;
        if (planetName(planetId) === "") return;
        failedColors = "";
        pendingColors = planetId;
        switchTimeout.restart();
        systemd("StartUnit", switchUnit + planetId + ".service", [new DBus.string("replace")],
                function() {}, function() { page.switchFailed(); });
    }
    function switchFailed() {
        if (pendingColors === "") return;
        failedColors = pendingColors;
        pendingColors = "";
        switchTimeout.stop();
    }
    onThemeColorsChanged: {
        if (pendingColors !== "" && themeColors === pendingColors) {
            pendingColors = "";
            switchTimeout.stop();
        }
    }
    // systemd accepts the request before the helper has run, so a helper that fails
    // shows up only as a style that never changes.
    Timer {
        id: switchTimeout
        interval: 20000
        onTriggered: page.switchFailed()
    }
    Component.onCompleted: systemd("GetUnitFileState", switchUnit + ".service", [],
        function() { page.canSwitch = true; page.probed = true; },
        function() { page.canSwitch = false; page.probed = true; })

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: page.probed && !page.canSwitch
            type: Kirigami.MessageType.Information
            text: "Switching the whole theme from here needs a systemd user session with the theme installed. In a terminal, \"uranus planet saturn\" does the same."
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: page.failedColors !== ""
            type: Kirigami.MessageType.Error
            text: "The theme did not switch to " + page.planetName(page.failedColors) + ". In a terminal, \"uranus planet " + page.failedColors + "\" shows what went wrong."
        }

        Kirigami.Heading {
            level: 4
            text: "Theme"
        }

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: page.pendingColors !== ""
                ? "Switching to " + page.planetName(page.pendingColors) + "…"
                : "Click a planet to give the whole desktop its colors. Your panels and wallpaper stay as they are."
        }

        GridLayout {
            Layout.fillWidth: true
            columns: Math.max(2, Math.min(page.themeChoices.length, Math.floor(page.width / 128)))
            columnSpacing: Kirigami.Units.smallSpacing
            rowSpacing: Kirigami.Units.smallSpacing

            Repeater {
                model: page.themeChoices

                QQC2.AbstractButton {
                    id: tile
                    required property var modelData
                    readonly property bool current: page.themeColors === modelData.id
                    readonly property bool pending: page.pendingColors === modelData.id

                    Layout.fillWidth: true
                    Layout.preferredHeight: 128
                    enabled: page.canSwitch && (page.pendingColors === "" || pending)
                    opacity: enabled ? 1.0 : 0.45
                    onClicked: page.switchTheme(modelData.id)
                    Accessible.name: modelData.name + (current ? ", current theme" : "")
                    Accessible.role: Accessible.Button

                    background: Rectangle {
                        radius: Kirigami.Units.cornerRadius
                        color: tile.current
                            ? Qt.alpha(Kirigami.Theme.highlightColor, 0.22)
                            : (tile.hovered || tile.pending ? Qt.alpha(Kirigami.Theme.textColor, 0.07) : "transparent")
                        border.width: tile.visualFocus || tile.current ? 2 : 1
                        border.color: tile.visualFocus
                            ? Kirigami.Theme.focusColor
                            : (tile.current ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.14))
                    }

                    contentItem: ColumnLayout {
                        spacing: Kirigami.Units.smallSpacing

                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 76
                            Layout.preferredHeight: 76

                            Image {
                                anchors.fill: parent
                                visible: tile.modelData.id !== "default"
                                source: visible ? Qt.resolvedUrl("../images/planets/" + tile.modelData.id + ".png") : ""
                                sourceSize: Qt.size(152, 152)
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                opacity: tile.pending ? 0.35 : 1.0
                            }
                            // Tonantzintla's own palette is shown by its own mark.
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 56
                                height: 56
                                visible: tile.modelData.id === "default"
                                source: "tonantzintla-mark"
                                opacity: tile.pending ? 0.35 : 1.0
                            }
                            QQC2.BusyIndicator {
                                anchors.centerIn: parent
                                running: tile.pending
                                visible: tile.pending
                            }
                        }

                        QQC2.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: tile.modelData.name
                            font.weight: tile.current ? Font.DemiBold : Font.Normal
                        }
                    }
                }
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        Kirigami.Heading {
            level: 4
            text: "This launcher"
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.Label {
                text: "Planet at its center:"
            }
            QQC2.ComboBox {
                id: launcherPlanet
                Layout.minimumWidth: 200
                model: page.launcherChoices
                textRole: "name"
                valueRole: "id"
                Accessible.name: "Planet at the center of this launcher"
                onActivated: page.cfg_planet = currentValue
                // Kept in step with the setting, including Defaults and a reopened dialog.
                function sync() {
                    const wanted = indexOfValue(page.cfg_planet);
                    currentIndex = wanted >= 0 ? wanted : 0;
                }
                Component.onCompleted: sync()
                Connections {
                    target: page
                    function onCfg_planetChanged() { launcherPlanet.sync(); }
                }
            }
        }

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: 0.75
            text: "Follow the theme shows the planet the theme is wearing, currently " + page.planetName(page.themePlanet) + ". Any other choice applies to this launcher only."
        }
    }
}
