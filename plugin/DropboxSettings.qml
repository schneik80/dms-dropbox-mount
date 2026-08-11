import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "rcloneDropbox"

    StyledText {
        width: parent.width
        text: "Dropbox Mount Settings"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: "Mounts the rclone 'Dropbox:' remote at ~/Dropbox. Use the bar widget to mount, unmount, and view logs."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    ToggleSetting {
        settingKey: "automount"
        label: "Automount on startup"
        description: "Mount Dropbox when DMS starts, once a network connection is available. If there is no connection at login, it waits up to 60 seconds and mounts as soon as one appears."
        defaultValue: true
    }

    StyledText {
        width: parent.width
        text: "The mount is left in place if the network drops later - rclone's cache keeps it usable and it reconnects on its own."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }
}
