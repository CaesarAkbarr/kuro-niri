import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

ShellRoot {
    id: shellRoot

    // 1. Desktop background widget: Clock + 20-week GitHub contribution graph
    PanelWindow {
        id: desktopWidget

        anchors {
            top: true
            left: true
        }
        margins {
            top: 56
            left: 56
        }

        implicitWidth: 360
        implicitHeight: 284
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell-desktop"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        property string ghUser: "CaesarAkbarr"
        property string currentTime: "00:00"
        property string currentSeconds: "00"
        property string currentDate: ""
        property var ghLevels: new Array(140).fill("0")
        property var palette: ["#141414", "#404040", "#737373", "#adadad", "#f0f0f0"]

        function updateClock() {
            const now = new Date();
            currentTime = Qt.formatDateTime(now, "HH:mm");
            currentSeconds = Qt.formatDateTime(now, "ss");
            currentDate = Qt.formatDateTime(now, "ddd, dd MMM yyyy").toUpperCase();
        }

        Component.onCompleted: updateClock()

        Timer {
            interval: 1000
            running: true
            repeat: true
            onTriggered: desktopWidget.updateClock()
        }

        Process {
            id: ghProc
            command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/gh_contrib.py", desktopWidget.ghUser]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    const raw = this.text.trim();
                    if (raw.length > 0) {
                        const items = raw.split(",");
                        if (items.length > 0) {
                            desktopWidget.ghLevels = items;
                        }
                    }
                }
            }
        }

        Timer {
            interval: 1800000
            running: true
            repeat: true
            onTriggered: ghProc.running = true
        }

        Rectangle {
            anchors.fill: parent
            color: "#d90d0d0d"
            border.color: "#e6e6e6"
            border.width: 1
            radius: 0

            Column {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 14

                Column {
                    width: parent.width
                    spacing: 4

                    Row {
                        spacing: 6
                        Text {
                            id: timeText
                            text: desktopWidget.currentTime
                            color: "#f0f0f0"
                            font.family: "Hack"
                            font.pixelSize: 52
                            font.bold: true
                        }
                        Text {
                            text: ":" + desktopWidget.currentSeconds
                            color: "#737373"
                            font.family: "Hack"
                            font.pixelSize: 22
                            font.bold: true
                            anchors.baseline: timeText.baseline
                        }
                    }

                    Text {
                        text: desktopWidget.currentDate
                        color: "#9e9e9e"
                        font.family: "Hack"
                        font.pixelSize: 12
                        font.letterSpacing: 1.5
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: "#333333"
                }

                Column {
                    width: parent.width
                    spacing: 8

                    Row {
                        width: parent.width
                        Text {
                            id: ghTitle
                            text: "GITHUB // " + desktopWidget.ghUser.toUpperCase()
                            color: "#9e9e9e"
                            font.family: "Hack"
                            font.pixelSize: 10
                            font.letterSpacing: 1.2
                        }
                        Item {
                            width: Math.max(0, parent.width - ghTitle.implicitWidth - ghWeeks.implicitWidth)
                            height: 1
                        }
                        Text {
                            id: ghWeeks
                            text: "20W"
                            color: "#666666"
                            font.family: "Hack"
                            font.pixelSize: 10
                            font.letterSpacing: 1.2
                        }
                    }

                    Grid {
                        rows: 7
                        columns: 20
                        flow: Grid.TopToBottom
                        rowSpacing: 4
                        columnSpacing: 4

                        Repeater {
                            model: desktopWidget.ghLevels
                            Rectangle {
                                property int lvl: Math.min(Math.max(parseInt(modelData) || 0, 0), 4)
                                width: 12
                                height: 12
                                radius: 0
                                color: desktopWidget.palette[lvl]
                                border.width: lvl === 0 ? 1 : 0
                                border.color: "#262626"
                            }
                        }
                    }
                }
            }
        }
    }

    // 2. Minimalist 1-bit monochrome OSD popup (volume, brightness, capslock, media, minimize)
    PanelWindow {
        id: osdWindow

        anchors {
            bottom: true
        }
        margins {
            bottom: 48
        }

        implicitWidth: 288
        implicitHeight: osdPercent >= 0 ? 64 : 40
        color: "transparent"
        visible: osdVisible

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-osd"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        property bool osdVisible: false
        property string osdLabel: ""
        property string osdValue: ""
        property int osdPercent: -1

        Timer {
            id: osdHideTimer
            interval: 1600
            repeat: false
            onTriggered: osdWindow.osdVisible = false
        }

        Process {
            id: capsWatchProc
            command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/caps_watch.py"]
            running: true
            stdout: SplitParser {
                onRead: data => {
                    const st = data.trim();
                    if (st === "ON" || st === "OFF") {
                        osdWindow.osdLabel = "CAPS";
                        osdWindow.osdValue = st;
                        osdWindow.osdPercent = -1;
                        osdWindow.osdVisible = true;
                        osdHideTimer.restart();
                    }
                }
            }
        }

        IpcHandler {
            target: "osd"

            function notify(label: string, value: string, percent: string): void {
                osdWindow.osdLabel = label;
                osdWindow.osdValue = value;
                osdWindow.osdPercent = (percent === "none" || percent === "") ? -1 : parseInt(percent);
                osdWindow.osdVisible = true;
                osdHideTimer.restart();
            }
        }

        Rectangle {
            anchors.fill: parent
            color: "#e60d0d0d"
            border.color: "#e6e6e6"
            border.width: 1
            radius: 0

            Column {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                Row {
                    width: parent.width
                    Text {
                        id: osdLabelText
                        text: osdWindow.osdLabel
                        color: "#f0f0f0"
                        font.family: "Hack"
                        font.pixelSize: 11
                        font.bold: true
                        font.letterSpacing: 1.5
                    }
                    Item {
                        width: Math.max(8, parent.width - osdLabelText.implicitWidth - osdValueText.implicitWidth)
                        height: 1
                    }
                    Text {
                        id: osdValueText
                        text: osdWindow.osdValue
                        color: "#adadad"
                        font.family: "Hack"
                        font.pixelSize: 11
                        font.letterSpacing: 1.0
                        elide: Text.ElideRight
                    }
                }

                Row {
                    visible: osdWindow.osdPercent >= 0
                    spacing: 3
                    anchors.horizontalCenter: parent.horizontalCenter

                    Repeater {
                        model: 20
                        Rectangle {
                            property int filledCount: Math.round(Math.min(Math.max(osdWindow.osdPercent, 0), 100) / 5)
                            width: 10
                            height: 10
                            radius: 0
                            color: index < filledCount ? "#f0f0f0" : "#1f1f1f"
                            border.width: index < filledCount ? 0 : 1
                            border.color: "#333333"
                        }
                    }
                }
            }
        }
    }
}
