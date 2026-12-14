import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import QtQuick

Scope {
    id: root

    property int msContagio: 1800
    property int msPerfil: 2000
    property int msFade: 130
    property real glow: 0.9
    property real lineW: 1.5

    readonly property string homeDir: Quickshell.env("HOME") || "/home/mithun"
    readonly property string statePath: homeDir + "/.local/state/caelestia/wallpaper/path.txt"
    readonly property string schemePath: homeDir + "/.local/state/caelestia/scheme.json"
    readonly property string fallbackWallpaper: "/etc/xdg/quickshell/caelestia/assets/wallpaper.webp"

    property string currentWallpaper: ""
    property string oldPath: ""
    property string newPath: ""
    property string kind: "contagio"
    property string fieldPath: ""
    property string linePath: ""
    property real cursorX: 0.5
    property real cursorY: 0.5

    // idle -> loading -> run -> held -> fadeout -> idle
    property string phase: "idle"
    property real t: 0
    property real fade: 0
    property int readyCount: 0
    property int gen: 0
    readonly property int screenCount: screens.instances.length
    readonly property bool active: phase !== "idle"

    property color ember: "#9ecedc"
    property color ink: "#dde7eb"
    property color paletteEmber: "#9ecedc"
    property color paletteInk: "#dde7eb"
    property real seed: 0

    function hexColor(v, fallback) {
        if (!v || typeof v !== "string") return fallback
        const s = v.startsWith("#") ? v : "#" + v
        return Qt.color(s)
    }

    function lifted(c) {
        return Qt.hsla(c.hslHue, Math.max(c.hslSaturation, 0.55),
                       Math.min(Math.max(c.hslLightness, 0.62), 0.82), 1)
    }

    function parseScheme(raw) {
        try {
            const obj = JSON.parse(raw)
            const cols = obj && obj.colours ? obj.colours : null
            if (!cols) return
            const keys = ["primary", "tertiary", "secondary", "term1", "term2", "term3", "term4", "term5", "term6"]
            const pal = []
            for (let i = 0; i < keys.length; i++) {
                if (cols[keys[i]]) pal.push(hexColor(cols[keys[i]], "#9ecedc"))
            }
            if (pal.length > 0) {
                const chroma = c => c.hslSaturation * (1 - Math.abs(2 * c.hslLightness - 1))
                root.paletteEmber = root.lifted(pal.reduce((a, b) => chroma(b) > chroma(a) ? b : a))
            }
            const lightKeys = ["onBackground", "onSurface", "text", "term15"]
            const lights = []
            for (let i = 0; i < lightKeys.length; i++) {
                if (cols[lightKeys[i]]) lights.push(hexColor(cols[lightKeys[i]], "#ffffff"))
            }
            if (lights.length > 0) {
                const luma = c => 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
                root.paletteInk = lights.reduce((a, b) => luma(b) > luma(a) ? b : a)
            }
        } catch (e) {}
    }

    FileView {
        id: wallStateFile
        path: root.statePath
        watchChanges: false
        onLoaded: {
            const p = text().trim()
            if (!root.currentWallpaper)
                root.currentWallpaper = p || root.fallbackWallpaper
        }
        onLoadFailed: {
            if (!root.currentWallpaper)
                root.currentWallpaper = root.fallbackWallpaper
        }
    }

    FileView {
        id: schemeFile
        path: root.schemePath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.parseScheme(text())
    }

    function prepare(o, n, k, f, l, cxStr, cyStr) {
        if (root.active) finish()
        const oldResolved = o || root.currentWallpaper || root.fallbackWallpaper
        root.oldPath = oldResolved
        root.newPath = n
        root.kind = k === "perfil" ? "perfil" : "contagio"
        root.fieldPath = f
        root.linePath = l || f
        const nx = Number(cxStr)
        const ny = Number(cyStr)
        root.cursorX = isFinite(nx) ? Math.min(Math.max(nx, 0), 1) : 0.5
        root.cursorY = isFinite(ny) ? Math.min(Math.max(ny, 0), 1) : 0.5
        root.t = 0
        root.fade = 0
        root.readyCount = 0
        root.gen++
        root.phase = "loading"
        watchdog.restart()
    }

    function screenReady() {
        if (root.phase !== "loading") return
        root.readyCount++
        if (root.readyCount < root.screenCount) return
        watchdog.stop()
        go()
    }

    function go() {
        if (root.phase !== "loading") return
        root.ember = root.paletteEmber
        root.ink = root.paletteInk
        root.seed = Math.random() * 100
        root.phase = "run"
        run.duration = root.kind === "perfil" ? root.msPerfil : root.msContagio
        run.restart()
        fadeIn.restart()
    }

    function maybeFinish() {
        if (run.running) return
        root.phase = "held"
        settle.restart()
    }

    function finish() {
        fadeIn.stop(); run.stop(); fadeOut.stop(); watchdog.stop(); settle.stop()
        if (root.newPath) root.currentWallpaper = root.newPath
        root.phase = "idle"; root.fade = 0; root.t = 0
        root.oldPath = ""; root.newPath = ""; root.fieldPath = ""; root.linePath = ""
    }

    NumberAnimation {
        id: fadeIn
        target: root
        property: "fade"
        from: 0
        to: 1
        duration: root.msFade
        easing.type: Easing.OutQuad
        onFinished: {
            if (root.newPath) root.currentWallpaper = root.newPath
        }
    }

    NumberAnimation {
        id: run
        target: root
        property: "t"
        from: 0
        to: 1
        easing.type: Easing.Linear
        onFinished: root.maybeFinish()
    }

    Timer {
        id: settle
        interval: 40
        onTriggered: {
            root.phase = "fadeout"
            fadeOut.restart()
        }
    }

    NumberAnimation {
        id: fadeOut
        target: root
        property: "fade"
        from: 1
        to: 0
        duration: root.msFade
        easing.type: Easing.OutQuad
        onFinished: root.finish()
    }

    Timer {
        id: watchdog
        interval: 3000
        onTriggered: root.finish()
    }

    IpcHandler {
        target: "wallfx"
        function play(oldImg: string, newImg: string, kind: string, field: string, line: string, cx: string, cy: string): string {
            root.prepare(oldImg, newImg, kind, field, line, cx, cy)
            return "ok"
        }
        function setDirect(path: string): string {
            root.finish()
            root.currentWallpaper = path
            return "ok"
        }
        function state(): string {
            return root.phase
        }
        function stop(): string {
            root.finish()
            return "ok"
        }
    }

    Variants {
        id: screens
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            visible: true
            color: "#000000"
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "quickshell:wallfx"

            Image {
                id: baseImg
                anchors.fill: parent
                asynchronous: true
                cache: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(win.width, win.height)
                source: root.currentWallpaper ? "file://" + root.currentWallpaper : ""
            }

            readonly property bool loaded: oldImg.status === Image.Ready && newImg.status === Image.Ready
                && fieldImg.status === Image.Ready && lineImg.status === Image.Ready
            onLoadedChanged: if (loaded) root.screenReady()

            Image {
                id: oldImg
                visible: false
                asynchronous: true
                cache: false
                source: root.oldPath ? "file://" + root.oldPath : ""
                sourceSize: Qt.size(win.width, win.height)
                fillMode: Image.PreserveAspectCrop
            }
            Image {
                id: newImg
                visible: false
                asynchronous: true
                cache: false
                source: root.newPath ? "file://" + root.newPath : ""
                sourceSize: Qt.size(win.width, win.height)
                fillMode: Image.PreserveAspectCrop
            }
            Image {
                id: fieldImg
                visible: false
                asynchronous: true
                cache: false
                smooth: root.kind === "perfil"
                source: root.fieldPath ? "file://" + root.fieldPath : ""
            }
            Image {
                id: lineImg
                visible: false
                asynchronous: true
                cache: false
                source: root.linePath ? "file://" + root.linePath : ""
            }

            function crop(img) {
                const iw = Math.max(img.implicitWidth, 1)
                const ih = Math.max(img.implicitHeight, 1)
                const s = Math.max(win.width / iw, win.height / ih)
                const w = win.width / (iw * s)
                const h = win.height / (ih * s)
                return Qt.vector4d((1 - w) / 2, (1 - h) / 2, w, h)
            }

            ShaderEffect {
                anchors.fill: parent
                visible: root.active && win.loaded
                opacity: root.fade
                property var oldTex: oldImg
                property var newTex: newImg
                property var fieldTex: fieldImg
                property var lineTex: lineImg
                property real t: root.t
                property real mode: root.kind === "perfil" ? 1 : 0
                property real sw: win.width
                property real sh: win.height
                property real fw: Math.max(fieldImg.implicitWidth, 1)
                property real fh: Math.max(fieldImg.implicitHeight, 1)
                property real lw: Math.max(lineImg.implicitWidth, 1)
                property real lh: Math.max(lineImg.implicitHeight, 1)
                property real glow: root.glow
                property real lineW: root.lineW
                property real sdRange: 16
                property real seed: root.seed
                property real cx: root.cursorX
                property real cy: root.cursorY
                property vector4d cropOld: win.crop(oldImg)
                property vector4d cropNew: win.crop(newImg)
                property color ember: root.ember
                property color ink: root.ink
                fragmentShader: Qt.resolvedUrl("shaders/wallfx.v1.frag.qsb")
            }
        }
    }
}
