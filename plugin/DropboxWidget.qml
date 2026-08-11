import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    layerNamespacePlugin: "dropbox-mount"

    readonly property string script: "\"$HOME\"/.config/DankMaterialShell/plugins/DropboxMount/dropbox-mount.sh"

    // `!== undefined` matters: `pluginData.automount || true` is always true,
    // so the toggle could never be turned off.
    readonly property bool automount: pluginData.automount !== undefined ? pluginData.automount : true

    // Link state only - the script does its own reachability probe before mounting.
    readonly property bool online: NetworkService.networkStatus !== "disconnected"

    property bool mounted: false
    property bool busy: false
    property bool startupHandled: false
    property string logText: ""

    // The bar injects pluginId and pluginService *after* this object is constructed,
    // so pluginData is still {} for a moment. Automount must not decide before then,
    // or the `true` default fires even when the user has turned it off.
    readonly property bool settingsReady: !!pluginService && pluginId !== ""
    property bool statusKnown: false

    readonly property string statusText: {
        if (busy)
            return "Working...";
        if (mounted)
            return "Mounted at ~/Dropbox";
        if (!online)
            return "Not mounted - no network";
        return "Not mounted";
    }

    function refreshStatus() {
        Proc.runCommand("rcloneDropbox.status", ["sh", "-c", script + " status"], (stdout, exitCode) => {
            root.mounted = exitCode === 0;
            root.statusKnown = true;
            root.maybeAutoMount();
        }, 100);
    }

    function doMount(waitForNetwork) {
        if (busy)
            return;
        root.busy = true;
        const args = waitForNetwork ? " mount --wait 60" : " mount";
        Proc.runCommand("rcloneDropbox.mount", ["sh", "-c", script + args + " 2>&1"], (stdout, exitCode) => {
            root.busy = false;
            if (exitCode !== 0)
                ToastService.showError("Dropbox mount failed", stdout.trim() || "See logs for details.");
            else
                ToastService.showInfo("Dropbox mounted");
            root.refreshStatus();
        }, 100);
    }

    function doUnmount() {
        if (busy)
            return;
        root.busy = true;
        Proc.runCommand("rcloneDropbox.unmount", ["sh", "-c", script + " unmount 2>&1"], (stdout, exitCode) => {
            root.busy = false;
            if (exitCode !== 0)
                ToastService.showError("Dropbox unmount failed", stdout.trim() || "The mount may be in use.");
            else
                ToastService.showInfo("Dropbox unmounted");
            root.refreshStatus();
        }, 100);
    }

    // Routed through the script so it opens whatever MOUNT_POINT the script uses.
    function openFolder() {
        Quickshell.execDetached(["sh", "-c", script + " open"]);
    }

    function openWeb() {
        Qt.openUrlExternally("https://www.dropbox.com/home");
    }

    function refreshLogs() {
        Proc.runCommand("rcloneDropbox.logs", ["sh", "-c", script + " logs 300"], stdout => {
            root.logText = stdout.trim() || "No log output yet.";
        }, 100);
    }

    property real quotaTotal: 0
    property real quotaUsed: 0
    readonly property bool quotaKnown: quotaTotal > 0
    readonly property real quotaRatio: quotaKnown ? Math.max(0, Math.min(1, quotaUsed / quotaTotal)) : 0

    // Account quota, not mount state - works whenever there is network.
    function refreshQuota() {
        if (!online)
            return;
        Proc.runCommand("rcloneDropbox.about", ["sh", "-c", script + " about"], (stdout, exitCode) => {
            if (exitCode !== 0 || !stdout.trim())
                return;
            try {
                const info = JSON.parse(stdout);
                root.quotaTotal = info.total || 0;
                root.quotaUsed = info.used || 0;
            } catch (e) {
                root.quotaTotal = 0;
            }
        }, 100);
    }

    function formatBytes(n) {
        if (!n || n <= 0)
            return "0 B";
        const units = ["B", "KB", "MB", "GB", "TB", "PB"];
        let i = 0;
        let v = n;
        while (v >= 1024 && i < units.length - 1) {
            v /= 1024;
            i++;
        }
        return (v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)) + " " + units[i];
    }

    // Runs once per shell session, whether the network was already up at login
    // or came up a moment later. `mount` is idempotent, so a dms restart is harmless.
    function maybeAutoMount() {
        if (!settingsReady || !statusKnown)
            return;
        if (startupHandled || !automount || mounted || busy || !online)
            return;
        root.startupHandled = true;
        root.doMount(true);
    }

    onOnlineChanged: maybeAutoMount()
    // Fires when the injected settings finally land, and on any later settings change.
    onPluginDataChanged: maybeAutoMount()
    onSettingsReadyChanged: {
        if (settingsReady)
            refreshStatus();
    }

    Component.onCompleted: refreshStatus()

    Timer {
        interval: 15000
        running: true
        repeat: true
        onTriggered: root.refreshStatus()
    }

    readonly property string pillIcon: {
        if (busy)
            return "cloud_sync";
        if (mounted)
            return "cloud_done";
        if (!online)
            return "cloud_off";
        return "cloud";
    }
    readonly property color pillColor: mounted && !busy ? Theme.primary : Theme.surfaceVariantText

    horizontalBarPill: Component {
        DankIcon {
            name: root.pillIcon
            size: root.iconSize
            color: root.pillColor
        }
    }

    verticalBarPill: Component {
        DankIcon {
            name: root.pillIcon
            size: root.iconSize
            color: root.pillColor
        }
    }

    property bool showLogs: false
    readonly property real sectionRadius: 6
    readonly property real logPanelHeight: 260
    readonly property real heroHeight: quotaKnown ? 116 : 84
    readonly property real tilesHeight: 78
    readonly property real logHeaderHeight: 40

    popoutWidth: 440
    // 40 header + hero + tiles + log header + optional log panel, plus spacing
    popoutHeight: 40 + heroHeight + tilesHeight + logHeaderHeight + Theme.spacingM * 3 + (showLogs ? logPanelHeight + Theme.spacingS : 0)

    popoutContent: Component {
        PopoutComponent {
            id: popoutColumn

            headerText: "Dropbox"
            showCloseButton: true

            readonly property real innerWidth: width - Theme.spacingS * 2

            Component.onCompleted: {
                root.refreshStatus();
                root.refreshQuota();
            }

            headerActions: Component {
                DankActionButton {
                    iconName: "refresh"
                    tooltipText: "Refresh"
                    onClicked: {
                        root.refreshStatus();
                        root.refreshQuota();
                        if (root.showLogs)
                            root.refreshLogs();
                    }
                }
            }

            // ---- Status card -------------------------------------------------
            StyledRect {
                x: Theme.spacingS
                width: popoutColumn.innerWidth
                height: root.heroHeight
                radius: root.sectionRadius
                color: root.mounted ? Theme.withAlpha(Theme.primary, 0.10) : Theme.surfaceContainerHigh
                border.width: 1
                border.color: root.mounted ? Theme.withAlpha(Theme.primary, 0.30) : Theme.withAlpha(Theme.outline, 0.10)

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.shortDuration
                        easing.type: Theme.standardEasing
                    }
                }

                Item {
                    anchors.fill: parent
                    anchors.margins: Theme.spacingM

                    // Circular status badge
                    Rectangle {
                        id: badge
                        width: 44
                        height: 44
                        radius: 22
                        anchors.left: parent.left
                        anchors.top: parent.top
                        color: root.mounted ? Theme.primary : Theme.withAlpha(Theme.surfaceVariantText, 0.18)

                        DankIcon {
                            anchors.centerIn: parent
                            name: root.pillIcon
                            size: Theme.iconSize
                            color: root.mounted ? Theme.onPrimary : Theme.surfaceVariantText
                        }

                        RotationAnimator {
                            target: badge
                            running: root.busy
                            from: 0
                            to: 360
                            duration: 1600
                            loops: Animation.Infinite
                            onRunningChanged: {
                                if (!running)
                                    badge.rotation = 0;
                            }
                        }
                    }

                    Column {
                        anchors.left: badge.right
                        anchors.leftMargin: Theme.spacingM
                        anchors.top: parent.top
                        anchors.topMargin: Theme.spacingXS
                        spacing: 2

                        StyledText {
                            text: root.busy ? "Working..." : (root.mounted ? "Mounted" : "Not mounted")
                            font.pixelSize: Theme.fontSizeLarge
                            font.weight: Font.Bold
                            color: root.mounted ? Theme.primary : Theme.surfaceText
                        }

                        StyledText {
                            text: root.mounted ? "~/Dropbox" : (root.online ? "Dropbox: is ready to mount" : "Waiting for a network connection")
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                        }
                    }

                    // Account usage
                    Item {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 30
                        visible: root.quotaKnown

                        Rectangle {
                            id: track
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: 6
                            radius: 3
                            color: Theme.withAlpha(Theme.surfaceVariantText, 0.20)

                            Rectangle {
                                width: Math.max(3, track.width * root.quotaRatio)
                                height: parent.height
                                radius: parent.radius
                                color: root.quotaRatio > 0.9 ? Theme.error : Theme.primary

                                Behavior on width {
                                    NumberAnimation {
                                        duration: Theme.shortDuration
                                        easing.type: Theme.standardEasing
                                    }
                                }
                            }
                        }

                        StyledText {
                            anchors.left: parent.left
                            anchors.top: track.bottom
                            anchors.topMargin: Theme.spacingXS
                            text: root.formatBytes(root.quotaUsed) + " used"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                        }

                        StyledText {
                            anchors.right: parent.right
                            anchors.top: track.bottom
                            anchors.topMargin: Theme.spacingXS
                            text: root.formatBytes(root.quotaTotal - root.quotaUsed) + " free"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: Theme.spacingM
            }

            // ---- Action tiles ------------------------------------------------
            // Inlined rather than a sibling ActionTile.qml: DMS loads plugin QML
            // with a ?t= cache-buster appended, which breaks same-directory type
            // resolution. Static model of 3 so state changes rebind, not rebuild.
            Row {
                x: Theme.spacingS
                width: popoutColumn.innerWidth
                spacing: Theme.spacingS

                readonly property real tileWidth: (width - Theme.spacingS * 2) / 3

                Repeater {
                    model: 3

                    delegate: Rectangle {
                        id: tile

                        required property int index

                        readonly property bool accent: index === 0
                        readonly property string iconName: index === 0 ? (root.mounted ? "eject" : "cloud_download") : index === 1 ? "folder_open" : "open_in_new"
                        readonly property string label: index === 0 ? (root.mounted ? "Unmount" : "Mount") : index === 1 ? "Open folder" : "Dropbox web"
                        readonly property bool tileEnabled: index === 0 ? (!root.busy && (root.mounted || root.online)) : index === 1 ? root.mounted : root.online

                        readonly property color baseColor: accent ? Theme.withAlpha(Theme.primary, 0.14) : Theme.surfaceContainerHigh
                        readonly property color hoverColor: accent ? Theme.withAlpha(Theme.primary, 0.24) : Theme.surfaceContainerHighest
                        readonly property color contentColor: accent ? Theme.primary : Theme.surfaceText

                        function trigger() {
                            if (index === 0) {
                                if (root.mounted)
                                    root.doUnmount();
                                else
                                    root.doMount(false);
                                return;
                            }
                            if (index === 1)
                                root.openFolder();
                            else
                                root.openWeb();
                            popoutColumn.closePopout();
                        }

                        width: parent.tileWidth
                        height: root.tilesHeight
                        radius: root.sectionRadius
                        color: tileArea.containsMouse && tileEnabled ? hoverColor : baseColor
                        opacity: tileEnabled ? 1 : 0.38
                        scale: tileArea.pressed && tileEnabled ? 0.97 : 1.0

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.shorterDuration
                                easing.type: Theme.standardEasing
                            }
                        }

                        Behavior on scale {
                            NumberAnimation {
                                duration: 100
                                easing.type: Theme.standardEasing
                            }
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: Theme.spacingXS

                            DankIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                name: tile.iconName
                                size: Theme.iconSize
                                color: tile.contentColor
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: tile.label
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: tile.contentColor
                            }
                        }

                        MouseArea {
                            id: tileArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: tile.tileEnabled
                            cursorShape: tile.tileEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: tile.trigger()
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: Theme.spacingM
            }

            // ---- Collapsible activity log -------------------------------------
            Rectangle {
                x: Theme.spacingS
                width: popoutColumn.innerWidth
                height: root.logHeaderHeight
                radius: root.sectionRadius
                color: logHeaderArea.containsMouse ? Theme.surfaceContainerHigh : "transparent"

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.shorterDuration
                        easing.type: Theme.standardEasing
                    }
                }

                DankIcon {
                    id: chevron
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    name: "expand_more"
                    size: Theme.iconSizeSmall
                    color: Theme.surfaceVariantText
                    rotation: root.showLogs ? 180 : 0

                    Behavior on rotation {
                        NumberAnimation {
                            duration: Theme.shortDuration
                            easing.type: Theme.standardEasing
                        }
                    }
                }

                StyledText {
                    anchors.left: chevron.right
                    anchors.leftMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Activity log"
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                }

                MouseArea {
                    id: logHeaderArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.showLogs = !root.showLogs;
                        if (root.showLogs)
                            root.refreshLogs();
                    }
                }
            }

            Item {
                width: parent.width
                height: Theme.spacingS
                visible: root.showLogs
            }

            StyledRect {
                x: Theme.spacingS
                width: popoutColumn.innerWidth
                height: root.logPanelHeight
                visible: root.showLogs
                radius: root.sectionRadius
                color: Theme.surfaceContainerHigh
                border.width: 0

                DankFlickable {
                    id: logFlick
                    anchors.fill: parent
                    anchors.margins: Theme.spacingS
                    contentWidth: width
                    contentHeight: logLabel.implicitHeight
                    clip: true

                    StyledText {
                        id: logLabel
                        width: logFlick.width
                        text: root.logText
                        font.family: "monospace"
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
