import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

ShellRoot {
    id: shellRoot

    // Adaptive wallpaper theme (updated live via extract_accent.py + IPC)
    property string themeAccent: "#e6e6e6"
    property string themeAccentDim: "#727272"
    property string themeAccentFg: "#0d0d0d"
    property var ghPalette: ["#141414", "#404040", "#737373", "#adadad", "#f0f0f0"]

    Process {
        id: themeProc
        command: ["cat", Quickshell.env("HOME") + "/.config/quickshell/theme.json"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const t = JSON.parse(this.text.trim());
                    if (t.accent) shellRoot.themeAccent = t.accent;
                    if (t.accent_dim) shellRoot.themeAccentDim = t.accent_dim;
                    if (t.accent_fg) shellRoot.themeAccentFg = t.accent_fg;
                    if (t.gh_palette && t.gh_palette.length === 5) shellRoot.ghPalette = t.gh_palette;
                } catch (e) {}
            }
        }
    }

    IpcHandler {
        target: "theme"

        function reload(): void {
            themeProc.running = true;
        }
    }

    // Shared state across desktop widgets & collapsible drawer
    property string wsLabel: "1"
    property int minCount: 0
    property var allStripKeys: ["BAT", "CPU", "GPU", "MEM", "TEMP", "DISK", "NET", "VOL", "BRT", "PWR"]
    property var stripPins: ["BAT", "CPU", "MEM"]
    property var sysMetrics: ({"BAT": "0%", "CPU": "0%", "GPU": "0%", "MEM": "0.0G", "TEMP": "--C", "DISK": "0%", "NET": "OFF", "VOL": "0%", "BRT": "0%", "PWR": "BAL"})
    property bool mediaActive: false
    property string mediaStatus: ""
    property string mediaText: ""
    property string audioSink: "DEFAULT"
    property var eqBars: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

    Process {
        id: eqWatchProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/eq_watch.py"]
        running: shellRoot.mediaActive && shellRoot.mediaStatus === "PLAY"
        onRunningChanged: {
            if (!running) shellRoot.eqBars = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        }
        stdout: SplitParser {
            onRead: data => {
                const parts = data.trim().split(",");
                if (parts.length === 12) {
                    const out = [];
                    for (let i = 0; i < 12; i++) {
                        const v = parseFloat(parts[i]);
                        out.push(isNaN(v) ? 0 : v);
                    }
                    shellRoot.eqBars = out;
                }
            }
        }
    }

    function isPinned(key) {
        return stripPins.indexOf(key) !== -1;
    }

    function togglePin(key) {
        let next = [];
        const has = isPinned(key);
        for (let i = 0; i < allStripKeys.length; i++) {
            const k = allStripKeys[i];
            if (k === key) {
                if (!has) next.push(k);
            } else if (isPinned(k)) {
                next.push(k);
            }
        }
        stripPins = next;
        savePinsProc.command = ["python3", "-c", "import json, os, sys; open(os.path.expanduser('~/.config/quickshell/strip_config.json'), 'w').write(sys.argv[1])", JSON.stringify(next)];
        savePinsProc.running = true;
    }

    Process {
        id: loadPinsProc
        command: ["cat", Quickshell.env("HOME") + "/.config/quickshell/strip_config.json"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(this.text.trim());
                    if (Array.isArray(arr)) shellRoot.stripPins = arr;
                } catch (e) {}
            }
        }
    }

    Process {
        id: savePinsProc
    }

    property bool drawerOpen: false
    property bool wifiOn: false
    property string wifiSsid: "OFF"
    property bool btOn: false
    property bool hotspotOn: false
    property int volPct: 0
    property bool volMuted: false
    property bool micMuted: false
    property int brtPct: 0
    property string powerProfile: "BAL"

    // Pomodoro state
    property bool pomoRunning: false
    property bool pomoIsBreak: false
    property int pomoTotal: 1500
    property int pomoLeft: 1500

    function formatTimer(sec) {
        const m = Math.floor(sec / 60);
        const s = sec % 60;
        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s;
    }

    function runCmd(args, refreshCtrl) {
        cmdRunner.command = args;
        cmdRunner.refreshAfter = refreshCtrl === true;
        cmdRunner.running = true;
    }

    Process {
        id: cmdRunner
        property bool refreshAfter: false
        onExited: {
            if (refreshAfter) {
                ctrlRefreshDelay.restart();
            }
            sysProc.running = true;
        }
    }

    Timer {
        id: ctrlRefreshDelay
        interval: 220
        repeat: false
        onTriggered: ctrlProc.running = true
    }

    // System status poller (workspace, minimized count, bat, cpu, mem, media)
    Process {
        id: sysProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/sys_status.py"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    shellRoot.wsLabel = d.ws || "1";
                    shellRoot.minCount = d.min || 0;
                    if (d.metrics) shellRoot.sysMetrics = d.metrics;
                    shellRoot.mediaActive = !!d.media_active;
                    shellRoot.mediaStatus = d.media_status || "";
                    shellRoot.mediaText = d.media_text || "";
                    shellRoot.audioSink = d.audio_sink || "DEFAULT";
                } catch (e) {}
            }
        }
    }

    Timer {
        interval: 2500
        running: true
        repeat: true
        onTriggered: sysProc.running = true
    }

    // Control center status poller (only runs when drawer opens or after toggles)
    Process {
        id: ctrlProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/ctrl_status.py"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    shellRoot.wifiOn = !!d.wifi;
                    shellRoot.wifiSsid = d.ssid || "OFF";
                    shellRoot.btOn = !!d.bt;
                    shellRoot.hotspotOn = !!d.hotspot;
                    shellRoot.volPct = d.vol || 0;
                    shellRoot.volMuted = !!d.vol_muted;
                    shellRoot.micMuted = !!d.mic_muted;
                    shellRoot.brtPct = d.brt || 0;
                    shellRoot.powerProfile = d.profile || "BAL";
                } catch (e) {}
            }
        }
    }

    Timer {
        interval: 4000
        running: shellRoot.drawerOpen
        repeat: true
        onTriggered: ctrlProc.running = true
    }

    // Pomodoro 1-second tick
    Timer {
        interval: 1000
        running: shellRoot.pomoRunning
        repeat: true
        onTriggered: {
            if (shellRoot.pomoLeft > 1) {
                shellRoot.pomoLeft -= 1;
            } else {
                shellRoot.pomoLeft = 0;
                shellRoot.pomoRunning = false;
                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "msg", "POMODORO", shellRoot.pomoIsBreak ? "BREAK DONE" : "FOCUS DONE", "none"], false);
            }
        }
    }

    // IPC handler for collapsible drawer (Mod+X)
    IpcHandler {
        target: "drawer"

        function toggle(): void {
            shellRoot.drawerOpen = !shellRoot.drawerOpen;
            if (shellRoot.drawerOpen) {
                ctrlProc.running = true;
            }
        }

        function close(): void {
            shellRoot.drawerOpen = false;
        }
    }

    // 1. Top-left desktop widget: Clock + Date + 20-week GitHub contribution graph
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

        Timer {
            id: ghRetryTimer
            interval: 10000
            running: false
            repeat: true
            onTriggered: ghProc.running = true
        }

        Process {
            id: ghProc
            command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/gh_contrib.py", desktopWidget.ghUser]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    const raw = this.text.trim();
                    if (raw === "RETRY" || raw.length === 0) {
                        ghRetryTimer.running = true;
                        return;
                    }
                    if (raw.startsWith("CACHED:")) {
                        const items = raw.slice(7).split(",");
                        if (items.length > 0) desktopWidget.ghLevels = items;
                        ghRetryTimer.running = true;
                        return;
                    }
                    const items = raw.split(",");
                    if (items.length > 0) {
                        desktopWidget.ghLevels = items;
                        ghRetryTimer.running = false;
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
            color: "#e80d0d0d"
            border.color: shellRoot.themeAccent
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
                                color: shellRoot.ghPalette[lvl]
                                border.width: lvl === 0 ? 1 : 0
                                border.color: "#262626"
                            }
                        }
                    }
                }
            }
        }
    }

    // 2. Bottom-right desktop pill: Workspace + Minimized Counter + Drawer Toggle
    PanelWindow {
        id: bottomRightPill

        anchors {
            bottom: true
            right: true
        }
        margins {
            bottom: 48
            right: 56
        }

        implicitWidth: 236
        implicitHeight: 36
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell-ws"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        Rectangle {
            anchors.fill: parent
            color: "#e80d0d0d"
            border.color: shellRoot.themeAccent
            border.width: 1
            radius: 0

            Row {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 6
                spacing: 10

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "WS " + shellRoot.wsLabel
                    color: "#f0f0f0"
                    font.family: "Hack"
                    font.pixelSize: 11
                    font.bold: true
                    font.letterSpacing: 1.2
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "//"
                    color: "#4a4a4a"
                    font.family: "Hack"
                    font.pixelSize: 11
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "MIN " + shellRoot.minCount
                    color: shellRoot.minCount > 0 ? "#f0f0f0" : "#737373"
                    font.family: "Hack"
                    font.pixelSize: 11
                    font.bold: shellRoot.minCount > 0
                    font.letterSpacing: 1.2

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-minimize", "restore"], false)
                    }
                }

                Item {
                    width: Math.max(4, parent.width - 170)
                    height: 1
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 46
                    height: 24
                    color: shellRoot.drawerOpen ? shellRoot.themeAccent : "#1a1a1a"
                    border.color: shellRoot.themeAccent
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: shellRoot.drawerOpen ? "[ - ]" : "[ + ]"
                        color: shellRoot.drawerOpen ? shellRoot.themeAccentFg : "#f0f0f0"
                        font.family: "Hack"
                        font.pixelSize: 10
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            shellRoot.drawerOpen = !shellRoot.drawerOpen;
                            if (shellRoot.drawerOpen) ctrlProc.running = true;
                        }
                    }
                }
            }
        }
    }

    // 3. Bottom-left desktop widget: Customizable Micro System Strip
    PanelWindow {
        id: bottomLeftWidget

        anchors {
            bottom: true
            left: true
        }
        margins {
            bottom: 48
            left: 56
        }

        implicitWidth: Math.max(220, sysStripRow.implicitWidth + 28)
        implicitHeight: shellRoot.stripPins.length > 0 ? 36 : 0
        visible: shellRoot.stripPins.length > 0
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell-sys"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        Column {
            anchors.fill: parent
            spacing: 6

            // Customizable Micro System Strip (right-click to edit pins)
            Rectangle {
                visible: shellRoot.stripPins.length > 0
                width: Math.max(220, sysStripRow.implicitWidth + 28)
                height: 36
                color: "#e80d0d0d"
                border.color: shellRoot.themeAccent
                border.width: 1

                Row {
                    id: sysStripRow
                    anchors.centerIn: parent
                    spacing: 10

                    Repeater {
                        model: shellRoot.stripPins
                        Row {
                            spacing: 10
                            Text {
                                visible: index > 0
                                text: "//"
                                color: "#4a4a4a"
                                font.family: "Hack"
                                font.pixelSize: 11
                            }
                            Text {
                                text: modelData + " " + (shellRoot.sysMetrics[modelData] !== undefined ? shellRoot.sysMetrics[modelData] : "--")
                                color: index === 0 ? "#f0f0f0" : "#cccccc"
                                font.family: "Hack"
                                font.pixelSize: 11
                                font.bold: index === 0
                                font.letterSpacing: 0.8
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        shellRoot.drawerOpen = true;
                        ctrlProc.running = true;
                    }
                }
            }
        }
    }

    // 3b. Top-right desktop widget: Auto-Hide Music Player + Equalizer + Volume + Output Switcher
    PanelWindow {
        id: topRightMedia

        anchors {
            top: true
            right: true
        }
        margins {
            top: 56
            right: 12
        }

        implicitWidth: 364
        implicitHeight: 146
        color: "transparent"
        visible: shellRoot.mediaActive || mediaCard.opacity > 0.01

        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell-media"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        Timer {
            id: mediaQuickRefresh
            interval: 220
            repeat: false
            onTriggered: sysProc.running = true
        }

        Rectangle {
            id: mediaCard
            width: 320
            height: 146
            y: 0
            x: shellRoot.mediaActive ? 0 : 44
            opacity: shellRoot.mediaActive ? 1.0 : 0.0
            color: "#e80d0d0d"
            border.color: shellRoot.themeAccent
            border.width: 1

            Behavior on x {
                NumberAnimation {
                    duration: shellRoot.mediaActive ? 280 : 200
                    easing.type: shellRoot.mediaActive ? Easing.OutCubic : Easing.InCubic
                }
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: shellRoot.mediaActive ? 240 : 180
                    easing.type: Easing.OutCubic
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                // Row 1: Track status & title
                Row {
                    width: parent.width
                    spacing: 8

                    Text {
                        text: (shellRoot.mediaActive ? shellRoot.mediaStatus : "IDLE") + " //"
                        color: shellRoot.mediaActive ? shellRoot.themeAccent : "#777777"
                        font.family: "Hack"
                        font.pixelSize: 11
                        font.bold: true
                        font.letterSpacing: 1.0
                    }

                    Text {
                        width: parent.width - 74
                        text: shellRoot.mediaActive ? shellRoot.mediaText.toUpperCase() : "NO MEDIA"
                        color: shellRoot.mediaActive ? "#e6e6e6" : "#666666"
                        font.family: "Hack"
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                // Row 2: 12-band Live Equalizer
                Rectangle {
                    width: parent.width
                    height: 24
                    color: "#111111"
                    border.color: "#2a2a2a"
                    border.width: 1

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 3
                        anchors.bottomMargin: 3
                        spacing: 4

                        Repeater {
                            model: 12
                            Item {
                                width: 20
                                height: 18

                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: Math.max(2, Math.round((shellRoot.eqBars[index] || 0) * 18))
                                    color: shellRoot.mediaStatus === "PLAY" ? shellRoot.themeAccent : "#444444"

                                    Behavior on height {
                                        NumberAnimation { duration: 70; easing.type: Easing.OutQuad }
                                    }
                                }
                            }
                        }
                    }
                }

                // Row 3: Transport (prev / play-pause / next) + Volume adjuster
                Row {
                    width: parent.width
                    spacing: 6

                    Rectangle {
                        width: 34; height: 26
                        color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                        Text { anchors.centerIn: parent; text: "<<"; color: "#e6e6e6"; font.family: "Hack"; font.pixelSize: 10; font.bold: true }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "media-prev"], false);
                                mediaQuickRefresh.restart();
                            }
                        }
                    }

                    Rectangle {
                        property bool playing: shellRoot.mediaActive && shellRoot.mediaStatus === "PLAY"
                        width: 42; height: 26
                        color: playing ? shellRoot.themeAccent : "#1a1a1a"
                        border.color: playing ? shellRoot.themeAccent : "#4a4a4a"
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: parent.playing ? "||" : ">"
                            color: parent.playing ? shellRoot.themeAccentFg : "#f0f0f0"
                            font.family: "Hack"; font.pixelSize: 10; font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "media-play"], false);
                                mediaQuickRefresh.restart();
                            }
                        }
                    }

                    Rectangle {
                        width: 34; height: 26
                        color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                        Text { anchors.centerIn: parent; text: ">>"; color: "#e6e6e6"; font.family: "Hack"; font.pixelSize: 10; font.bold: true }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "media-next"], false);
                                mediaQuickRefresh.restart();
                            }
                        }
                    }

                    Item { width: 6; height: 1 }

                    Rectangle {
                        width: 28; height: 26
                        color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                        Text { anchors.centerIn: parent; text: "-"; color: "#e6e6e6"; font.family: "Hack"; font.pixelSize: 11; font.bold: true }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "vol-down"], false);
                                mediaQuickRefresh.restart();
                            }
                        }
                    }

                    Rectangle {
                        property bool muted: (shellRoot.sysMetrics["VOL"] || "") === "MUTE"
                        width: 96; height: 26
                        color: muted ? "#261414" : "#141414"
                        border.color: muted ? "#774444" : "#3a3a3a"
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "VOL " + (shellRoot.sysMetrics["VOL"] || "--")
                            color: parent.muted ? "#999999" : "#f0f0f0"
                            font.family: "Hack"; font.pixelSize: 10; font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "vol-mute"], false);
                                mediaQuickRefresh.restart();
                            }
                            onWheel: wheel => {
                                const act = wheel.angleDelta.y > 0 ? "vol-up" : "vol-down";
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", act], false);
                                mediaQuickRefresh.restart();
                            }
                        }
                    }

                    Rectangle {
                        width: 28; height: 26
                        color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                        Text { anchors.centerIn: parent; text: "+"; color: "#e6e6e6"; font.family: "Hack"; font.pixelSize: 11; font.bold: true }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "vol-up"], false);
                                mediaQuickRefresh.restart();
                            }
                        }
                    }
                }

                // Row 4: Audio output switcher (L-click: cycle sink, R-click: pavucontrol)
                Rectangle {
                    width: parent.width
                    height: 24
                    color: "#141414"
                    border.color: "#3a3a3a"
                    border.width: 1

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "OUT //"
                            color: "#9e9e9e"
                            font.family: "Hack"; font.pixelSize: 9; font.bold: true
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 78
                            text: shellRoot.audioSink
                            color: "#e6e6e6"
                            font.family: "Hack"; font.pixelSize: 9
                            elide: Text.ElideRight
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "[SW]"
                            color: shellRoot.themeAccent
                            font.family: "Hack"; font.pixelSize: 9; font.bold: true
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                shellRoot.runCmd(["pavucontrol"], false);
                            } else {
                                shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-audio-sink", "next"], false);
                                mediaQuickRefresh.restart();
                            }
                        }
                    }
                }
            }
        }
    }

    // 4. Collapsible 1-Bit Control Center + Pomodoro Drawer (Overlay, toggle via [+] or Mod+X)
    PanelWindow {
        id: controlDrawer

        anchors {
            bottom: true
            right: true
        }
        margins {
            bottom: 64
            right: 56
        }

        implicitWidth: 320
        implicitHeight: 534
        color: "transparent"
        visible: shellRoot.drawerOpen || drawerCard.opacity > 0.01

        property string powerConfirm: ""
        onVisibleChanged: if (!visible) powerConfirm = ""

        Timer {
            id: powerConfirmTimer
            interval: 4000
            repeat: false
            onTriggered: controlDrawer.powerConfirm = ""
        }

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-drawer"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        Rectangle {
            id: drawerCard
            width: 320
            height: 506
            x: 0
            y: shellRoot.drawerOpen ? 0 : 28
            opacity: shellRoot.drawerOpen ? 1.0 : 0.0
            color: "#ec0d0d0d"

            Behavior on y {
                NumberAnimation {
                    duration: shellRoot.drawerOpen ? 260 : 180
                    easing.type: shellRoot.drawerOpen ? Easing.OutCubic : Easing.InCubic
                }
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: shellRoot.drawerOpen ? 220 : 160
                    easing.type: Easing.OutCubic
                }
            }
            border.color: shellRoot.themeAccent
            border.width: 1
            radius: 0

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                // Header
                Row {
                    width: parent.width
                    Text {
                        id: drawerTitle
                        anchors.verticalCenter: parent.verticalCenter
                        text: "CONTROL // CENTER"
                        color: "#f0f0f0"
                        font.family: "Hack"
                        font.pixelSize: 11
                        font.bold: true
                        font.letterSpacing: 1.5
                    }
                    Item {
                        width: Math.max(8, parent.width - drawerTitle.implicitWidth - 28)
                        height: 1
                    }
                    Rectangle {
                        width: 24
                        height: 20
                        color: "#1a1a1a"
                        border.color: "#666666"
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "X"
                            color: "#f0f0f0"
                            font.family: "Hack"
                            font.pixelSize: 10
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: shellRoot.drawerOpen = false
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: "#333333" }

                // 2x3 Quick Toggles Grid
                Grid {
                    columns: 3
                    rowSpacing: 8
                    columnSpacing: 8
                    width: parent.width

                    // WIFI
                    Rectangle {
                        width: 92; height: 48
                        color: shellRoot.wifiOn ? shellRoot.themeAccent : "#141414"
                        border.color: shellRoot.wifiOn ? shellRoot.themeAccent : "#3a3a3a"
                        border.width: 1
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "WIFI"
                                color: shellRoot.wifiOn ? shellRoot.themeAccentFg : "#9e9e9e"
                                font.family: "Hack"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 82; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                text: shellRoot.wifiOn ? shellRoot.wifiSsid.toUpperCase() : "OFF"
                                color: shellRoot.wifiOn ? shellRoot.themeAccentFg : "#666666"
                                font.family: "Hack"; font.pixelSize: 9
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["nm-connection-editor"], false);
                                } else {
                                    shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-toggle", "wifi"], true);
                                }
                            }
                        }
                    }

                    // BLUETOOTH
                    Rectangle {
                        width: 92; height: 48
                        color: shellRoot.btOn ? shellRoot.themeAccent : "#141414"
                        border.color: shellRoot.btOn ? shellRoot.themeAccent : "#3a3a3a"
                        border.width: 1
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "BT"
                                color: shellRoot.btOn ? shellRoot.themeAccentFg : "#9e9e9e"
                                font.family: "Hack"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: shellRoot.btOn ? "ON" : "OFF"
                                color: shellRoot.btOn ? shellRoot.themeAccentFg : "#666666"
                                font.family: "Hack"; font.pixelSize: 9
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["blueman-manager"], false);
                                } else {
                                    shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-toggle", "bt"], true);
                                }
                            }
                        }
                    }

                    // HOTSPOT
                    Rectangle {
                        width: 92; height: 48
                        color: shellRoot.hotspotOn ? shellRoot.themeAccent : "#141414"
                        border.color: shellRoot.hotspotOn ? shellRoot.themeAccent : "#3a3a3a"
                        border.width: 1
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "HOTSPOT"
                                color: shellRoot.hotspotOn ? shellRoot.themeAccentFg : "#9e9e9e"
                                font.family: "Hack"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: shellRoot.hotspotOn ? "ON" : "OFF"
                                color: shellRoot.hotspotOn ? shellRoot.themeAccentFg : "#666666"
                                font.family: "Hack"; font.pixelSize: 9
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["nm-connection-editor"], false);
                                } else {
                                    shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-toggle", "hotspot"], true);
                                }
                            }
                        }
                    }

                    // AUDIO MUTE
                    Rectangle {
                        width: 92; height: 48
                        color: !shellRoot.volMuted ? shellRoot.themeAccent : "#141414"
                        border.color: !shellRoot.volMuted ? shellRoot.themeAccent : "#3a3a3a"
                        border.width: 1
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "AUDIO"
                                color: !shellRoot.volMuted ? shellRoot.themeAccentFg : "#9e9e9e"
                                font.family: "Hack"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: shellRoot.volMuted ? "MUTED" : shellRoot.volPct + "%"
                                color: !shellRoot.volMuted ? shellRoot.themeAccentFg : "#666666"
                                font.family: "Hack"; font.pixelSize: 9
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["pavucontrol"], false);
                                } else {
                                    shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "vol-mute"], true);
                                }
                            }
                        }
                    }

                    // MIC MUTE
                    Rectangle {
                        width: 92; height: 48
                        color: !shellRoot.micMuted ? shellRoot.themeAccent : "#141414"
                        border.color: !shellRoot.micMuted ? shellRoot.themeAccent : "#3a3a3a"
                        border.width: 1
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "MIC"
                                color: !shellRoot.micMuted ? shellRoot.themeAccentFg : "#9e9e9e"
                                font.family: "Hack"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: shellRoot.micMuted ? "MUTED" : "LIVE"
                                color: !shellRoot.micMuted ? shellRoot.themeAccentFg : "#666666"
                                font.family: "Hack"; font.pixelSize: 9
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["pavucontrol"], false);
                                } else {
                                    shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "mic-mute"], true);
                                }
                            }
                        }
                    }

                    // POWER PROFILE
                    Rectangle {
                        width: 92; height: 48
                        color: "#1a1a1a"
                        border.color: "#808080"
                        border.width: 1
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "POWER"
                                color: "#f0f0f0"
                                font.family: "Hack"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: shellRoot.powerProfile
                                color: "#adadad"
                                font.family: "Hack"; font.pixelSize: 9
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-toggle", "profile"], true)
                        }
                    }
                }

                // Volume & Brightness quick steppers
                Row {
                    width: parent.width
                    spacing: 8

                    Rectangle {
                        width: 142; height: 28
                        color: "#141414"; border.color: "#333333"; border.width: 1
                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 8; anchors.rightMargin: 8
                            spacing: 6
                            Text { anchors.verticalCenter: parent.verticalCenter; text: "VOL"; color: "#9e9e9e"; font.family: "Hack"; font.pixelSize: 10 }
                            Item { width: 12; height: 1 }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter; text: "[-]"
                                color: "#f0f0f0"; font.family: "Hack"; font.pixelSize: 10; font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "vol-down"], true) }
                            }
                            Text { anchors.verticalCenter: parent.verticalCenter; width: 32; horizontalAlignment: Text.AlignHCenter; text: shellRoot.volPct + "%"; color: "#cccccc"; font.family: "Hack"; font.pixelSize: 10 }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter; text: "[+]"
                                color: "#f0f0f0"; font.family: "Hack"; font.pixelSize: 10; font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "vol-up"], true) }
                            }
                        }
                    }

                    Rectangle {
                        width: 142; height: 28
                        color: "#141414"; border.color: "#333333"; border.width: 1
                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 8; anchors.rightMargin: 8
                            spacing: 6
                            Text { anchors.verticalCenter: parent.verticalCenter; text: "BRT"; color: "#9e9e9e"; font.family: "Hack"; font.pixelSize: 10 }
                            Item { width: 12; height: 1 }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter; text: "[-]"
                                color: "#f0f0f0"; font.family: "Hack"; font.pixelSize: 10; font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "bright-down"], true) }
                            }
                            Text { anchors.verticalCenter: parent.verticalCenter; width: 32; horizontalAlignment: Text.AlignHCenter; text: shellRoot.brtPct + "%"; color: "#cccccc"; font.family: "Hack"; font.pixelSize: 10 }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter; text: "[+]"
                                color: "#f0f0f0"; font.family: "Hack"; font.pixelSize: 10; font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-osd", "bright-up"], true) }
                            }
                        }
                    }
                }

                // Window & wallpaper quick actions
                Row {
                    width: parent.width
                    spacing: 8
                    Rectangle {
                        width: 92; height: 26
                        color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                        Text { anchors.centerIn: parent; text: "MIN (" + shellRoot.minCount + ")"; color: "#f0f0f0"; font.family: "Hack"; font.pixelSize: 9; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { shellRoot.drawerOpen = false; shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-minimize", "restore"], false); } }
                    }
                    Rectangle {
                        width: 92; height: 26
                        color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                        Text { anchors.centerIn: parent; text: "DESKTOP"; color: "#f0f0f0"; font.family: "Hack"; font.pixelSize: 9; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { shellRoot.drawerOpen = false; shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-show-desktop"], false); } }
                    }
                    Rectangle {
                        width: 92; height: 26
                        color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                        Text { anchors.centerIn: parent; text: "WALLPAPER"; color: "#f0f0f0"; font.family: "Hack"; font.pixelSize: 9; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { shellRoot.drawerOpen = false; shellRoot.runCmd([Quickshell.env("HOME") + "/.local/bin/niri-wall-picker"], false); } }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: "#333333" }

                // Customizable System Strip Pins
                Column {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "STRIP // PINS"
                        color: "#9e9e9e"
                        font.family: "Hack"
                        font.pixelSize: 10
                        font.letterSpacing: 1.2
                    }

                    Flow {
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: shellRoot.allStripKeys
                            Rectangle {
                                property bool active: shellRoot.stripPins.indexOf(modelData) !== -1
                                width: 53
                                height: 22
                                color: active ? shellRoot.themeAccent : "#141414"
                                border.color: active ? shellRoot.themeAccent : "#3a3a3a"
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: parent.active ? shellRoot.themeAccentFg : "#888888"
                                    font.family: "Hack"
                                    font.pixelSize: 9
                                    font.bold: parent.active
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: shellRoot.togglePin(modelData)
                                }
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: "#333333" }

                // 1-Bit Focus / Pomodoro Timer
                Column {
                    width: parent.width
                    spacing: 8

                    Row {
                        width: parent.width
                        Text {
                            id: pomoTitle
                            anchors.verticalCenter: parent.verticalCenter
                            text: "POMODORO // " + (shellRoot.pomoIsBreak ? "BREAK" : "FOCUS")
                            color: "#9e9e9e"
                            font.family: "Hack"
                            font.pixelSize: 10
                            font.letterSpacing: 1.2
                        }
                        Item {
                            width: Math.max(8, parent.width - pomoTitle.implicitWidth - pomoClock.implicitWidth)
                            height: 1
                        }
                        Text {
                            id: pomoClock
                            anchors.verticalCenter: parent.verticalCenter
                            text: shellRoot.formatTimer(shellRoot.pomoLeft)
                            color: "#f0f0f0"
                            font.family: "Hack"
                            font.pixelSize: 16
                            font.bold: true
                        }
                    }

                    Row {
                        spacing: 3
                        anchors.horizontalCenter: parent.horizontalCenter
                        Repeater {
                            model: 20
                            Rectangle {
                                property int filled: Math.round(((shellRoot.pomoTotal - shellRoot.pomoLeft) / Math.max(1, shellRoot.pomoTotal)) * 20)
                                width: 11
                                height: 8
                                color: index < filled ? shellRoot.themeAccent : "#1f1f1f"
                                border.width: index < filled ? 0 : 1
                                border.color: "#333333"
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 8

                        Rectangle {
                            width: 92; height: 26
                            color: shellRoot.pomoRunning ? shellRoot.themeAccent : "#1a1a1a"
                            border.color: shellRoot.themeAccent; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: shellRoot.pomoRunning ? "PAUSE" : "START"
                                color: shellRoot.pomoRunning ? shellRoot.themeAccentFg : "#f0f0f0"
                                font.family: "Hack"; font.pixelSize: 10; font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (shellRoot.pomoLeft === 0) shellRoot.pomoLeft = shellRoot.pomoTotal;
                                    shellRoot.pomoRunning = !shellRoot.pomoRunning;
                                }
                            }
                        }

                        Rectangle {
                            width: 92; height: 26
                            color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: shellRoot.pomoIsBreak ? "25M WORK" : "5M BREAK"
                                color: "#cccccc"; font.family: "Hack"; font.pixelSize: 10
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    shellRoot.pomoRunning = false;
                                    shellRoot.pomoIsBreak = !shellRoot.pomoIsBreak;
                                    shellRoot.pomoTotal = shellRoot.pomoIsBreak ? 300 : 1500;
                                    shellRoot.pomoLeft = shellRoot.pomoTotal;
                                }
                            }
                        }

                        Rectangle {
                            width: 92; height: 26
                            color: "#1a1a1a"; border.color: "#4a4a4a"; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: "RESET"
                                color: "#cccccc"; font.family: "Hack"; font.pixelSize: 10
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    shellRoot.pomoRunning = false;
                                    shellRoot.pomoLeft = shellRoot.pomoTotal;
                                }
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: "#333333" }

                // Power actions (2-click confirm to prevent accidental clicks)
                Row {
                    width: parent.width
                    spacing: 8

                    Rectangle {
                        property bool armed: controlDrawer.powerConfirm === "suspend"
                        width: 92; height: 26
                        color: armed ? shellRoot.themeAccent : "#141414"
                        border.color: armed ? shellRoot.themeAccent : "#4a4a4a"
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: parent.armed ? "CONFIRM?" : "SLEEP"
                            color: parent.armed ? shellRoot.themeAccentFg : "#cccccc"
                            font.family: "Hack"; font.pixelSize: 10; font.bold: parent.armed
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (controlDrawer.powerConfirm === "suspend") {
                                    controlDrawer.powerConfirm = "";
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["systemctl", "suspend"], false);
                                } else {
                                    controlDrawer.powerConfirm = "suspend";
                                    powerConfirmTimer.restart();
                                }
                            }
                        }
                    }

                    Rectangle {
                        property bool armed: controlDrawer.powerConfirm === "reboot"
                        width: 92; height: 26
                        color: armed ? shellRoot.themeAccent : "#141414"
                        border.color: armed ? shellRoot.themeAccent : "#4a4a4a"
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: parent.armed ? "CONFIRM?" : "RESTART"
                            color: parent.armed ? shellRoot.themeAccentFg : "#cccccc"
                            font.family: "Hack"; font.pixelSize: 10; font.bold: parent.armed
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (controlDrawer.powerConfirm === "reboot") {
                                    controlDrawer.powerConfirm = "";
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["systemctl", "reboot"], false);
                                } else {
                                    controlDrawer.powerConfirm = "reboot";
                                    powerConfirmTimer.restart();
                                }
                            }
                        }
                    }

                    Rectangle {
                        property bool armed: controlDrawer.powerConfirm === "poweroff"
                        width: 92; height: 26
                        color: armed ? shellRoot.themeAccent : "#141414"
                        border.color: armed ? shellRoot.themeAccent : "#4a4a4a"
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: parent.armed ? "CONFIRM?" : "SHUTDOWN"
                            color: parent.armed ? shellRoot.themeAccentFg : "#cccccc"
                            font.family: "Hack"; font.pixelSize: 10; font.bold: parent.armed
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (controlDrawer.powerConfirm === "poweroff") {
                                    controlDrawer.powerConfirm = "";
                                    shellRoot.drawerOpen = false;
                                    shellRoot.runCmd(["systemctl", "poweroff"], false);
                                } else {
                                    controlDrawer.powerConfirm = "poweroff";
                                    powerConfirmTimer.restart();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 5. Minimalist 1-bit monochrome OSD popup (Overlay, bottom-center)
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
            id: minWatchProc
            command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/min_watch.py"]
            running: true
            stdout: SplitParser {
                onRead: data => {
                    const line = data.trim();
                    if (line.startsWith("RESTORED\t")) {
                        const val = line.split("\t")[1] || "WINDOW";
                        osdWindow.osdLabel = "RESTORED";
                        osdWindow.osdValue = val;
                        osdWindow.osdPercent = -1;
                        osdWindow.osdVisible = true;
                        osdHideTimer.restart();
                        sysProc.running = true;
                    } else if (line === "REFRESH") {
                        sysProc.running = true;
                    }
                }
            }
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
            border.color: shellRoot.themeAccent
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
                            color: index < filledCount ? shellRoot.themeAccent : "#1f1f1f"
                            border.width: index < filledCount ? 0 : 1
                            border.color: "#333333"
                        }
                    }
                }
            }
        }
    }
}
