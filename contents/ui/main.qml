import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Effects
import QtCore
import Qt.labs.folderlistmodel

import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg

PlasmoidItem {
    id: root

    readonly property var cfg: Plasmoid.configuration

    // ---- paths ---------------------------------------------------------------
    readonly property string desktopPath: urlToPath(StandardPaths.writableLocation(StandardPaths.DesktopLocation))
    readonly property string fencePath: cfg.folderName ? desktopPath + "/.fences/" + cfg.folderName : ""
    readonly property string helper: urlToPath(Qt.resolvedUrl("../code/fence.sh"))

    // ---- tabs ----------------------------------------------------------------
    // The fence folder is the first tab ("main"); further tabs are <fence>/.tabs/<id>,
    // and <fence>/.fence-tabs keeps their titles and order (see fence.sh).
    property var tabs: [{ id: "main", title: cfg.title }]
    readonly property bool hasTabs: tabs.length > 1
    readonly property string currentTabId: tabs.some(t => t.id === cfg.currentTab) ? cfg.currentTab : tabs[0].id
    readonly property int currentTabIndex: Math.max(0, tabs.findIndex(t => t.id === currentTabId))
    readonly property string tabPath: tabDir(currentTabId)    // folder shown right now
    function tabDir(id) { return !fencePath ? "" : id === "main" ? fencePath : fencePath + "/.tabs/" + id }

    // ---- appearance ----------------------------------------------------------
    // backgroundStyle: 0 Plasma style, 1 Plasma translucent, 2 colour scheme, 3 custom colour, 4 none
    readonly property int bgStyle: cfg.backgroundStyle
    readonly property bool svgStyle: bgStyle === 0 || bgStyle === 1
    readonly property real bgOpacity: cfg.backgroundOpacity / 100
    readonly property color textColor: {
        if (bgStyle <= 2) return Kirigami.Theme.textColor
        if (bgStyle === 3 && bgOpacity > 0.5 && luminance(cfg.backgroundColor) > 0.55) return "#1b1e20"
        return "#ffffff"
    }
    readonly property bool textShadow: cfg.textShadow && luminance(textColor) > 0.5
    readonly property int iconSize: cfg.iconSize
    readonly property var iconSizes: [16, 22, 32, 48, 64, 96, 128, 192, 256]
    readonly property int itemWidth: Math.round(Math.max(iconSize + Kirigami.Units.largeSpacing * 2,
                                                          iconSize * 0.6 + Kirigami.Units.gridUnit * 3.5))

    // ---- blur behind ---------------------------------------------------------
    // KWin cannot blur behind desktop widgets (they are drawn inside the desktop window,
    // together with the wallpaper), so the fence blurs the wallpaper itself, using the
    // same strength table and colour matrix as KWin's Blur / Better Blur DX.
    readonly property var wallpaperItem: Plasmoid.containment ? Plasmoid.containment.wallpaperGraphicsObject : null
    property var systemBlur: null                   // {effect, strength, noise, brightness, saturation, contrast}
    readonly property bool blurOn: cfg.blurBehind && !!wallpaperItem
    readonly property bool useSystemBlur: cfg.blurSource === 0 && !!systemBlur && systemBlur.effect !== "none"
    readonly property var blurParams: useSystemBlur ? systemBlur
        : { strength: cfg.blurStrength, noise: cfg.blurNoise, brightness: cfg.blurBrightness,
            saturation: cfg.blurSaturation, contrast: cfg.blurContrast }
    readonly property real blurRadius: kawaseRadius(blurParams.strength)
    readonly property matrix4x4 blurColorMatrix: colorMatrix(blurParams.saturation / 100, blurParams.contrast / 100,
                                                             blurParams.brightness / 100)

    // ---- behaviour -----------------------------------------------------------
    readonly property bool singleClick: cfg.clickMode === 1 || (cfg.clickMode === 0 && Qt.styleHints.singleClickActivation)
    readonly property bool locked: cfg.locked
    property bool peek: false                       // temporarily unrolled (hover / drag)
    readonly property bool collapsed: cfg.rolledUp && cfg.showTitleBar && !peek
    onCollapsedChanged: if (collapsed) clearSelection()

    // ---- state ---------------------------------------------------------------
    property var allItems: []
    property bool ready: false
    property bool renaming: false
    property string renameTarget: ""                // "" = the fence title, otherwise a tab id
    property bool rebuildAfterDrag: false
    property int selectionRevision: 0
    property int selectedCount: 0
    property int anchorIndex: -1
    property var draggedNames: []                   // names being dragged out of this fence
    property var pendingMove: null                  // reorder to apply once our own drag ends
    property bool dropInside: false

    readonly property var sortKey: [cfg.sortMode, cfg.sortDescending, cfg.foldersFirst, cfg.manualOrder]
    onSortKeyChanged: rebuildTimer.restart()

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation
    toolTipMainText: cfg.title

    ListModel { id: itemsModel }

    // ---- small helpers -------------------------------------------------------
    function luminance(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
    function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
    function urlToPath(u) {
        const s = String(u).replace(/^file:\/\//, "")
        try { return decodeURIComponent(s) } catch (e) { return s }
    }
    function pathToUrl(p) { return "file://" + p.split("/").map(encodeURIComponent).join("/") }
    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }
    function helperCmd(args) { return "bash " + q(helper) + " " + args.map(q).join(" ") }

    // ---- listing and sorting -------------------------------------------------
    function refresh(cb) {
        if (!tabPath) return
        const dir = tabPath
        exec.run(helperCmd(["list", dir, Qt.locale().name]), out => {
            if (dir !== tabPath) return     // tab changed meanwhile
            const items = []
            for (const line of out.split("\n")) {
                const f = line.split("\t")
                if (f.length < 8) continue
                items.push({ fileName: f[0], name: f[1], iconName: f[2], fallbackIcon: f[3],
                             isDir: f[4] === "1", mtime: Number(f[5]) || 0, mime: f[6],
                             linkTarget: f[7], path: dir + "/" + f[0], selected: false })
            }
            allItems = items
            ready = true
            rebuild()
            if (typeof cb === "function") cb()
        })
    }

    function sortedItems() {
        const items = allItems.slice()
        const byName = (a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: "base", numeric: true })
        if (cfg.sortMode === 3) {
            const order = new Map()
            Array.from(cfg.manualOrder || []).forEach((n, i) => order.set(n, i))
            const pos = it => { const k = orderKey(it.fileName); return order.has(k) ? order.get(k) : Number.MAX_SAFE_INTEGER }
            items.sort((a, b) => (pos(a) - pos(b)) || byName(a, b))
        } else {
            const dir = cfg.sortDescending ? -1 : 1
            const base = cfg.sortMode === 1 ? ((a, b) => a.mime.localeCompare(b.mime) || byName(a, b))
                       : cfg.sortMode === 2 ? ((a, b) => (a.mtime - b.mtime) || byName(a, b))
                       : byName
            items.sort((a, b) => {
                if (cfg.foldersFirst && a.isDir !== b.isDir) return a.isDir ? -1 : 1
                return dir * base(a, b)
            })
        }
        return items
    }

    function rebuild() {
        // never replace delegates while one of them is being dragged
        if (draggedNames.length) { rebuildAfterDrag = true; return }
        const selected = new Set()
        for (let i = 0; i < itemsModel.count; ++i)
            if (itemsModel.get(i).selected) selected.add(itemsModel.get(i).fileName)
        const items = sortedItems()
        for (const it of items) it.selected = selected.has(it.fileName)

        let sameOrder = items.length === itemsModel.count
        for (let i = 0; sameOrder && i < items.length; ++i)
            sameOrder = itemsModel.get(i).fileName === items[i].fileName
        if (sameOrder) {
            // update in place so the view keeps its scroll position
            for (let i = 0; i < items.length; ++i) itemsModel.set(i, items[i])
        } else {
            itemsModel.clear()
            for (const it of items) itemsModel.append(it)
        }
        selectionChanged()
    }

    // Move the named items so they start at view position `pos`; switches to manual order.
    function moveItemsTo(names, pos) {
        const current = []
        for (let i = 0; i < itemsModel.count; ++i) current.push(itemsModel.get(i).fileName)
        const moving = new Set(names)
        let before = 0
        for (let i = 0; i < Math.min(pos, current.length); ++i) if (moving.has(current[i])) before++
        const rest = current.filter(n => !moving.has(n))
        const block = current.filter(n => moving.has(n))
        rest.splice(Math.max(0, Math.min(rest.length, pos - before)), 0, ...block)
        const others = Array.from(cfg.manualOrder || []).filter(k => !isCurrentTabKey(k))
        cfg.manualOrder = others.concat(rest.map(orderKey))
        cfg.sortMode = 3
        rebuild()
    }

    // manual order entries: "name" for the first tab, "<tab id>/name" for the others
    function orderKey(name) { return currentTabId === "main" ? name : currentTabId + "/" + name }
    function isCurrentTabKey(k) { return currentTabId === "main" ? k.indexOf("/") < 0 : k.startsWith(currentTabId + "/") }

    // ---- tabs ----------------------------------------------------------------
    function loadTabs(cb) {
        if (!fencePath) return
        exec.run(helperCmd(["tabs", fencePath]), out => {
            const list = []
            for (const line of out.split("\n")) {
                const f = line.split("\t")
                if (f[0]) list.push({ id: f[0], title: f[1] || f[0] })
            }
            tabs = list.length ? list : [{ id: "main", title: cfg.title }]
            if (typeof cb === "function") cb()
        })
    }
    function cleanTitle(t) { return String(t).replace(/[\t\n\r]+/g, " ").trim() }
    function switchTab(id)     { if (id !== currentTabId) cfg.currentTab = id }
    function switchTabBy(d) {
        const n = tabs.length
        switchTab(tabs[(currentTabIndex + d + n) % n].id)
    }
    function addTab() {
        exec.run(helperCmd(["tabadd", fencePath, cleanTitle(cfg.title), i18n("New Tab")]), out => {
            const id = out.trim()
            loadTabs(() => { if (id) { switchTab(id); startRename(id) } })
        })
    }
    function renameTab(id, title) { exec.run(helperCmd(["tabrename", fencePath, id, cleanTitle(title)]), () => loadTabs()) }
    function moveTab(id, d)       { exec.run(helperCmd(["tabmove", fencePath, id, String(d)]), () => loadTabs()) }
    function removeTab(id)        { exec.run(helperCmd(["tabremove", fencePath, id, desktopPath]), () => loadTabs(() => refresh())) }
    function tabTitle(id)         { const t = tabs.find(t => t.id === id); return t ? t.title : "" }
    function startRename(target)  { renameTarget = target; renaming = true }
    // move files (from any tab of this fence) into another tab
    function moveToTab(paths, id) {
        if (paths.length) exec.run(helperCmd(["add", tabDir(id), desktopPath].concat(paths)), () => refresh())
    }

    // ---- selection -----------------------------------------------------------
    function selectionChanged() {
        let n = 0
        for (let i = 0; i < itemsModel.count; ++i) if (itemsModel.get(i).selected) n++
        selectedCount = n
        selectionRevision++
    }
    function setSelected(fn) {
        for (let i = 0; i < itemsModel.count; ++i) {
            const v = !!fn(i)
            if (itemsModel.get(i).selected !== v) itemsModel.setProperty(i, "selected", v)
        }
        selectionChanged()
    }
    function clearSelection()  { setSelected(i => false) }
    function selectAll()       { setSelected(i => true) }
    function selectOnly(idx)   { anchorIndex = idx; setSelected(i => i === idx) }
    function toggleSelected(idx) {
        anchorIndex = idx
        itemsModel.setProperty(idx, "selected", !itemsModel.get(idx).selected)
        selectionChanged()
    }
    function selectRange(idx) {
        const a = anchorIndex < 0 ? idx : anchorIndex
        setSelected(i => i >= Math.min(a, idx) && i <= Math.max(a, idx))
    }
    function selectedIndices() {
        const r = []
        for (let i = 0; i < itemsModel.count; ++i) if (itemsModel.get(i).selected) r.push(i)
        return r
    }
    // what an action on item `idx` applies to: the whole selection if idx is part of it
    function targetIndices(idx) {
        return idx >= 0 && idx < itemsModel.count && itemsModel.get(idx).selected ? selectedIndices() : [idx]
    }
    function pathsOf(ix) { return ix.map(i => itemsModel.get(i).path) }
    function namesOf(ix) { return ix.map(i => itemsModel.get(i).fileName) }
    function urisOf(ix)  { return ix.map(i => pathToUrl(itemsModel.get(i).path)).join("\r\n") + "\r\n" }

    // ---- actions -------------------------------------------------------------
    function addUrls(urls, pos, tabId) {
        const paths = []
        for (const u of urls) {
            const s = String(u)
            if (s.startsWith("file://")) paths.push(urlToPath(s))
            else if (s.startsWith("applications:")) paths.push(s)
        }
        if (!paths.length) return
        const intoOtherTab = !!tabId && tabId !== currentTabId
        exec.run(helperCmd(["add", tabDir(tabId || currentTabId), desktopPath].concat(paths)), out => {
            const added = out.split("\n").filter(n => n.length)
            refresh(() => { if (!intoOtherTab && pos >= 0 && added.length) moveItemsTo(added, pos) })
        })
    }
    function openItems(ix)      { if (ix.length) exec.run(helperCmd(["open"].concat(pathsOf(ix)))) }
    function releaseItems(ix)   { exec.run(helperCmd(["release", tabPath, desktopPath].concat(namesOf(ix))), () => refresh()) }
    function trashItems(ix)     { exec.run(helperCmd(["trash"].concat(pathsOf(ix))), () => refresh()) }
    function showProperties(ix) { exec.run(helperCmd(["properties"].concat(ix.map(i => pathToUrl(itemsModel.get(i).path))))) }
    function showTarget(i)      { exec.run(helperCmd(["showitem", pathToUrl(itemsModel.get(i).linkTarget)])) }
    function openFenceFolder()  { exec.run(helperCmd(["open", tabPath])) }
    function releaseAll()       { exec.run(helperCmd(["releaseall", fencePath, desktopPath]), () => loadTabs(() => refresh())) }
    function setRolledUp(v)     { peek = false; cfg.rolledUp = v }
    function removeFence() {
        exec.run(helperCmd(["releaseall", fencePath, desktopPath]), () => {
            const a = Plasmoid.internalAction("remove")
            if (a) a.trigger()
        })
    }
    function configure() {
        const a = Plasmoid.internalAction("configure")
        if (a) a.trigger()
    }
    // Approximate pixel radius of KWin's dual-Kawase blur for a strength of 1-15. Uses the
    // same step table as KWin: 15 steps spread over 4 downsample iterations.
    function kawaseRadius(strength) {
        const ranges = [[1, 2], [2, 3], [2, 5], [3, 8]]
        const total = ranges.reduce((a, r) => a + r[1] - r[0], 0)
        const steps = []
        let remaining = 15
        for (let i = 0; i < ranges.length; ++i) {
            let n = Math.ceil((ranges[i][1] - ranges[i][0]) / total * 15)
            remaining -= n
            if (remaining < 0) n += remaining
            for (let j = 1; j <= n; ++j)
                steps.push({ iteration: i + 1, offset: ranges[i][0] + (ranges[i][1] - ranges[i][0]) / n * j })
        }
        const st = steps[Math.max(1, Math.min(15, Math.round(strength))) - 1]
        return st.offset * Math.pow(2, st.iteration) * 1.5
    }
    // KWin's colorTransformMatrix(): contrast * saturation * brightness
    function colorMatrix(s, c, b) {
        const r = (1 - s) * 0.2126, g = (1 - s) * 0.7152, bl = (1 - s) * 0.0722
        const sat = Qt.matrix4x4(r + s, r, r, 0,  g, g + s, g, 0,  bl, bl, bl + s, 0,  0, 0, 0, 1)
        const t = (1 - c) / 2
        const con = Qt.matrix4x4(c, 0, 0, 0,  0, c, 0, 0,  0, 0, c, 0,  t, t, t, 1)
        const bri = Qt.matrix4x4(b, 0, 0, 0,  0, b, 0, 0,  0, 0, b, 0,  0, 0, 0, 1)
        return con.times(sat).times(bri)
    }
    function readSystemBlur() {
        exec.run(helperCmd(["blurconfig"]), out => {
            const f = out.trim().split("\t")
            if (f.length < 6) return
            const v = { effect: f[0], strength: +f[1], noise: +f[2], brightness: +f[3], saturation: +f[4], contrast: +f[5] }
            if (JSON.stringify(v) !== JSON.stringify(systemBlur)) systemBlur = v
        })
    }

    function stepIconSize(d) {
        let i = 0
        for (let k = 1; k < iconSizes.length; ++k)
            if (Math.abs(iconSizes[k] - iconSize) < Math.abs(iconSizes[i] - iconSize)) i = k
        cfg.iconSize = iconSizes[Math.max(0, Math.min(iconSizes.length - 1, i + d))]
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        property var callbacks: ({})
        property int counter: 0
        function run(cmd, cb) {
            const source = cmd + " # " + (++counter)   // unique, so identical commands still run
            callbacks[source] = cb
            connectSource(source)
        }
        onNewData: (source, data) => {
            const cb = callbacks[source]
            delete callbacks[source]
            disconnectSource(source)
            if (typeof cb === "function") cb(data["stdout"] || "")
        }
    }

    // Watches the fence folder so changes made elsewhere (Dolphin, the desktop) show up.
    FolderListModel {
        folder: root.ready ? root.pathToUrl(root.tabPath) : ""
        showDirs: true
        showHidden: false
        onCountChanged: refreshTimer.restart()
    }
    Timer { id: refreshTimer; interval: 150; onTriggered: root.refresh() }
    // follow changes to the blur effect's settings
    Timer {
        interval: 15000
        repeat: true
        running: root.cfg.blurBehind && root.cfg.blurSource === 0
        triggeredOnStart: true
        onTriggered: root.readSystemBlur()
    }
    Timer { id: rebuildTimer; interval: 0; onTriggered: root.rebuild() }
    Timer {
        id: pendingMoveTimer
        interval: 0
        onTriggered: {
            const m = root.pendingMove
            root.pendingMove = null
            if (m) root.moveItemsTo(m.names, m.pos)
        }
    }

    onFencePathChanged: loadTabs()
    onTabPathChanged: { anchorIndex = -1; itemsModel.clear(); refresh() }
    Component.onCompleted: {
        if (!cfg.folderName) cfg.folderName = "Fence-" + Plasmoid.id
        loadTabs()
        refresh()
    }

    // Shown in Plasma's own menu for the widget (edit mode, widget handle).
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Rename Fence…")
            icon.name: "edit-rename"
            onTriggered: root.startRename("")
        },
        PlasmaCore.Action {
            text: i18n("Add Tab")
            icon.name: "tab-new"
            onTriggered: root.addTab()
        },
        PlasmaCore.Action {
            text: cfg.rolledUp ? i18n("Unroll") : i18n("Roll Up")
            icon.name: cfg.rolledUp ? "arrow-down" : "arrow-up"
            onTriggered: root.setRolledUp(!cfg.rolledUp)
        },
        PlasmaCore.Action {
            text: i18n("Lock Fence")
            icon.name: "object-locked"
            checkable: true
            checked: root.locked
            onTriggered: cfg.locked = !cfg.locked
        },
        PlasmaCore.Action {
            text: i18n("Open Fence Folder")
            icon.name: "folder-open"
            onTriggered: root.openFenceFolder()
        },
        PlasmaCore.Action {
            text: i18n("Return All Icons to Desktop")
            icon.name: "edit-undo"
            enabled: itemsModel.count > 0
            onTriggered: root.releaseAll()
        }
    ]

    // A menu item whose check mark always mirrors `on` (clicking does not break the binding).
    component CheckItem: PlasmaComponents.MenuItem {
        property bool on
        checkable: true
        checked: on
        onToggled: checked = Qt.binding(() => on)
    }

    // ---- UI ------------------------------------------------------------------
    fullRepresentation: Item {
        id: fence
        Layout.minimumWidth: Kirigami.Units.gridUnit * 6
        Layout.minimumHeight: frame.collapsedHeight
        Layout.preferredWidth: Kirigami.Units.gridUnit * 24
        Layout.preferredHeight: Kirigami.Units.gridUnit * 12

        property bool dropHover: false
        property int dropPos: -1
        property int dropTab: -1                    // tab under a drag

        // view position at which a drop at (x, y) (in contentArea coordinates) inserts
        function insertPosAt(x, y) {
            const cx = x - grid.x + grid.contentX
            const cy = y - grid.y + grid.contentY
            const col = Math.max(0, Math.min(grid.cols - 1, Math.floor(cx / grid.cellWidth)))
            const frac = cx / grid.cellWidth - col
            const row = Math.max(0, Math.floor(cy / grid.cellHeight))
            return Math.min(itemsModel.count, row * grid.cols + col + (frac > 0.5 ? 1 : 0))
        }

        Item {
            id: frame
            anchors { left: parent.left; right: parent.right; top: parent.top }
            readonly property real padTop: root.svgStyle ? bgSvg.margins.top : 0
            readonly property real padBottom: root.svgStyle ? bgSvg.margins.bottom : 0
            readonly property real padLeft: root.svgStyle ? bgSvg.margins.left : 0
            readonly property real padRight: root.svgStyle ? bgSvg.margins.right : 0
            readonly property real collapsedHeight: header.height + padTop + padBottom
            readonly property real radius: root.cfg.cornerRadius >= 0 ? root.cfg.cornerRadius : Kirigami.Units.cornerRadius
            height: root.collapsed ? collapsedHeight : fence.height
            Behavior on height { NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic } }

            // -- blurred wallpaper (drawn under the background)
            Item {
                id: blurLayer
                anchors.fill: parent
                visible: root.blurOn && width > 0 && height > 0

                // where the fence sits on the wallpaper; touching every ancestor's x/y makes
                // this follow the widget when it is moved or resized
                readonly property rect area: {
                    const wp = root.wallpaperItem
                    if (!wp || !visible) return Qt.rect(0, 0, 0, 0)
                    let deps = 0
                    for (let p = blurLayer; p; p = p.parent) deps += p.x + p.y + p.width
                    for (let p = wp; p; p = p.parent) deps += p.x + p.y
                    const pt = blurLayer.mapToItem(wp, 0, 0)
                    return Qt.rect(pt.x, pt.y, width, height)
                }
                // blur a bit more than the fence so its edges are not darkened
                readonly property real pad: Math.ceil(root.blurRadius * 1.5)
                readonly property rect padded: {
                    const wp = root.wallpaperItem
                    if (!wp || area.width <= 0) return Qt.rect(0, 0, 1, 1)
                    const x0 = Math.max(0, Math.floor(area.x - pad)), y0 = Math.max(0, Math.floor(area.y - pad))
                    const x1 = Math.min(wp.width, Math.ceil(area.x + area.width + pad))
                    const y1 = Math.min(wp.height, Math.ceil(area.y + area.height + pad))
                    return Qt.rect(x0, y0, Math.max(1, x1 - x0), Math.max(1, y1 - y0))
                }

                ShaderEffectSource {
                    id: wallpaperSource
                    visible: false
                    sourceItem: blurLayer.visible ? root.wallpaperItem : null
                    sourceRect: blurLayer.padded
                    width: blurLayer.padded.width
                    height: blurLayer.padded.height
                    live: true
                    smooth: true
                }
                MultiEffect {
                    id: blurEffect
                    visible: false
                    layer.enabled: blurLayer.visible
                    source: wallpaperSource
                    width: blurLayer.padded.width
                    height: blurLayer.padded.height
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blurMax: 64
                    blur: Math.min(1, root.blurRadius / 64)
                    blurMultiplier: Math.max(0, root.blurRadius / 64 - 1)
                }
                // the fence's shape: the Plasma style's frame, or a rounded rectangle
                Item {
                    id: blurMask
                    anchors.fill: parent
                    visible: false
                    layer.enabled: blurLayer.visible
                    KSvg.FrameSvgItem {
                        anchors.fill: parent
                        visible: root.svgStyle
                        imagePath: bgSvg.imagePath
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: !root.svgStyle
                        radius: frame.radius
                        color: "white"
                    }
                }
                ShaderEffect {
                    anchors.fill: parent
                    property var source: blurEffect
                    property var maskSource: blurMask
                    property matrix4x4 colorMatrix: root.blurColorMatrix
                    property vector4d cropRect: Qt.vector4d(
                        (blurLayer.area.x - blurLayer.padded.x) / blurLayer.padded.width,
                        (blurLayer.area.y - blurLayer.padded.y) / blurLayer.padded.height,
                        blurLayer.area.width / blurLayer.padded.width,
                        blurLayer.area.height / blurLayer.padded.height)
                    property real noiseStrength: root.blurParams.noise
                    fragmentShader: Qt.resolvedUrl("../shaders/fenceblur.frag.qsb")
                }
            }

            // -- backgrounds
            KSvg.FrameSvgItem {
                id: bgSvg
                anchors.fill: parent
                visible: root.svgStyle
                imagePath: root.bgStyle === 1 ? "widgets/translucentbackground" : "widgets/background"
                opacity: root.bgOpacity
            }
            Rectangle {
                anchors.fill: parent
                visible: !root.svgStyle
                radius: frame.radius
                color: root.bgStyle === 2 ? root.withAlpha(Kirigami.Theme.backgroundColor, root.bgOpacity)
                     : root.bgStyle === 3 ? root.withAlpha(root.cfg.backgroundColor, root.bgOpacity)
                     : "transparent"
                border.width: root.cfg.showBorder && root.bgStyle !== 4 ? 1 : 0
                border.color: root.withAlpha(root.textColor, 0.18)
            }
            Rectangle {   // drop highlight
                anchors.fill: parent
                radius: root.svgStyle ? Kirigami.Units.cornerRadius : frame.radius
                color: "transparent"
                border.width: 2
                border.color: Kirigami.Theme.highlightColor
                visible: fence.dropHover
            }

            HoverHandler {
                id: hover
                onHoveredChanged: {
                    if (!root.cfg.hoverUnroll || !root.cfg.rolledUp) return
                    if (hovered) { peekClose.stop(); peekOpen.restart() }
                    else { peekOpen.stop(); peekClose.restart() }
                }
            }
            Timer { id: peekOpen; interval: 250; onTriggered: root.peek = true }
            Timer {
                id: peekClose
                interval: 600
                onTriggered: {
                    if (hover.hovered || root.dropInside || itemMenu.opened || fenceMenu.opened) restart()
                    else root.peek = false
                }
            }

            Item {
                id: inner
                anchors.fill: parent
                anchors.topMargin: frame.padTop
                anchors.bottomMargin: frame.padBottom
                anchors.leftMargin: frame.padLeft
                anchors.rightMargin: frame.padRight
                clip: true

                // -- title bar
                Rectangle {
                    id: header
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    visible: root.cfg.showTitleBar
                    height: visible ? titleLabel.implicitHeight + Kirigami.Units.smallSpacing * 3 : 0
                    radius: root.svgStyle ? 0 : frame.radius
                    color: root.svgStyle ? "transparent"
                         : root.bgStyle === 4 ? Qt.rgba(0, 0, 0, 0.35)
                         : root.withAlpha(Qt.darker(root.bgStyle === 3 ? root.cfg.backgroundColor : Kirigami.Theme.backgroundColor, 1.5),
                                          Math.min(1, root.bgOpacity + 0.15))
                    Rectangle {   // square off the bottom corners while unrolled
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: parent.radius
                        color: parent.color
                        visible: !root.collapsed && parent.radius > 0
                    }
                    Rectangle {   // separator for Plasma-style backgrounds
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 1
                        color: root.withAlpha(root.textColor, 0.2)
                        visible: root.svgStyle && !root.collapsed
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.largeSpacing
                        anchors.rightMargin: Kirigami.Units.largeSpacing
                        spacing: Kirigami.Units.smallSpacing
                        visible: !root.renaming && !root.hasTabs

                        PlasmaComponents.Label {
                            id: titleLabel
                            Layout.fillWidth: true
                            text: root.cfg.title + (root.cfg.showCountRolledUp && root.cfg.rolledUp && itemsModel.count > 0
                                                    ? "  ·  " + itemsModel.count : "")
                            color: root.textColor
                            font.weight: Font.DemiBold
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * [0.85, 1, 1.25][root.cfg.titleSize]
                            horizontalAlignment: [Text.AlignLeft, Text.AlignHCenter, Text.AlignRight][root.cfg.titleAlignment]
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                        }
                        Kirigami.Icon {
                            visible: root.locked
                            source: "object-locked"
                            color: root.textColor
                            isMask: true
                            Layout.preferredWidth: Kirigami.Units.iconSizes.small
                            Layout.preferredHeight: Kirigami.Units.iconSizes.small
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: mouse => { if (mouse.button === Qt.RightButton) fenceMenu.popup() }
                        onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) root.setRolledUp(!root.cfg.rolledUp) }
                    }

                    // tabs, shown in place of the title once a fence has more than one
                    RowLayout {
                        id: tabBar
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.smallSpacing / 2
                        spacing: Kirigami.Units.smallSpacing / 2
                        visible: root.hasTabs && !root.renaming
                        // pills: dark on light text, light on dark text
                        readonly property color pillColor: root.luminance(root.textColor) > 0.5 ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(1, 1, 1, 0.55)

                        Repeater {
                            model: root.tabs
                            delegate: Item {
                                id: tabItem
                                required property int index
                                required property var modelData
                                readonly property bool active: modelData.id === root.currentTabId
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1    // equal widths

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Math.min(height / 2, Kirigami.Units.cornerRadius * 1.5)
                                    color: fence.dropTab === tabItem.index ? root.withAlpha(Kirigami.Theme.highlightColor, 0.5)
                                         : tabBar.pillColor
                                    opacity: tabItem.active || fence.dropTab === tabItem.index ? 1 : tabMouse.containsMouse ? 0.5 : 0
                                    Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
                                }
                                PlasmaComponents.Label {
                                    anchors.fill: parent
                                    anchors.leftMargin: Kirigami.Units.smallSpacing
                                    anchors.rightMargin: Kirigami.Units.smallSpacing
                                    text: tabItem.modelData.title
                                    color: root.textColor
                                    opacity: tabItem.active ? 1 : 0.6
                                    font.weight: Font.DemiBold
                                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * [0.85, 1, 1.25][root.cfg.titleSize]
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                }
                                MouseArea {
                                    id: tabMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton) {
                                            tabMenu.tabId = tabItem.modelData.id
                                            tabMenu.popup()
                                        } else {
                                            root.switchTab(tabItem.modelData.id)
                                        }
                                    }
                                    onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) root.setRolledUp(!root.cfg.rolledUp) }
                                }
                            }
                        }
                        // scroll over the tabs to switch between them
                        WheelHandler {
                            target: null
                            property real accum: 0
                            onWheel: ev => {
                                accum += ev.angleDelta.y || ev.angleDelta.x
                                if (Math.abs(accum) >= 120) { root.switchTabBy(accum > 0 ? -1 : 1); accum = 0 }
                            }
                        }
                    }

                    PlasmaComponents.TextField {
                        id: titleEdit
                        anchors.centerIn: parent
                        width: Math.min(parent.width - Kirigami.Units.smallSpacing * 2, Kirigami.Units.gridUnit * 14)
                        visible: root.renaming
                        horizontalAlignment: Text.AlignHCenter
                        onVisibleChanged: if (visible) {
                            text = root.renameTarget ? root.tabTitle(root.renameTarget) : root.cfg.title
                            selectAll(); forceActiveFocus()
                        }
                        onAccepted: {
                            const t = root.cleanTitle(text)
                            if (t) {
                                if (root.renameTarget) root.renameTab(root.renameTarget, t)
                                else root.cfg.title = t
                            }
                            root.renaming = false
                        }
                        Keys.onEscapePressed: root.renaming = false
                        onActiveFocusChanged: if (!activeFocus) root.renaming = false
                    }
                }

                // -- icon area
                Item {
                    id: contentArea
                    anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
                    anchors.margins: Kirigami.Units.smallSpacing
                    visible: !root.collapsed || frame.height > frame.collapsedHeight + 1

                    // empty space: click clears, drag draws a selection rectangle, right-click opens the fence menu
                    MouseArea {
                        id: bgMouse
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        property point origin
                        property bool banding: false
                        onPressed: mouse => {
                            grid.forceActiveFocus()
                            if (mouse.button === Qt.RightButton) return
                            if (!(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) root.clearSelection()
                            origin = Qt.point(mouse.x, mouse.y)
                            banding = true
                        }
                        onPositionChanged: mouse => {
                            if (!banding) return
                            band.x = Math.min(origin.x, mouse.x); band.y = Math.min(origin.y, mouse.y)
                            band.width = Math.abs(mouse.x - origin.x); band.height = Math.abs(mouse.y - origin.y)
                            band.visible = band.width > 3 || band.height > 3
                            if (!band.visible) return
                            // band in content coordinates
                            const bx0 = band.x - grid.x + grid.contentX, by0 = band.y - grid.y + grid.contentY
                            const bx1 = bx0 + band.width, by1 = by0 + band.height
                            const inset = (grid.cellWidth - root.itemWidth) / 2
                            root.setSelected(i => {
                                const x0 = (i % grid.cols) * grid.cellWidth + inset
                                const y0 = Math.floor(i / grid.cols) * grid.cellHeight
                                return x0 < bx1 && x0 + root.itemWidth > bx0 && y0 < by1 && y0 + grid.cellHeight - root.cfg.verticalGap > by0
                            })
                        }
                        onReleased: { banding = false; band.visible = false }
                        onCanceled: { banding = false; band.visible = false }
                        onClicked: mouse => { if (mouse.button === Qt.RightButton) fenceMenu.popup() }
                    }

                    GridView {
                        id: grid
                        anchors.fill: parent
                        model: itemsModel
                        // The grid handles the wheel (and touch flicks) itself, like Plasma's Folder View
                        // widget; on the desktop a wheel event the grid ignores never reaches the fence.
                        // Mouse drags are left to the icons (drag and drop) and the background (selection).
                        acceptedButtons: Qt.NoButton
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        currentIndex: -1
                        focus: true
                        QQC2.ScrollBar.vertical: PlasmaComponents.ScrollBar {}

                        readonly property int baseCellWidth: root.itemWidth + root.cfg.horizontalGap
                        readonly property int cols: Math.max(1, Math.floor(width / baseCellWidth))
                        readonly property int labelLines: root.cfg.showLabels ? root.cfg.labelLines : 0
                        cellWidth: root.cfg.spreadIcons ? Math.floor(width / cols) : baseCellWidth
                        cellHeight: root.iconSize + labelLines * metrics.height + Kirigami.Units.smallSpacing * (labelLines ? 4 : 3)
                                    + root.cfg.verticalGap
                        leftMargin: !root.cfg.spreadIcons && root.cfg.iconAlignment === 1
                                    ? Math.floor((width - Math.min(cols, Math.max(1, count)) * baseCellWidth) / 2) : 0

                        FontMetrics { id: metrics; font: Kirigami.Theme.defaultFont }
                        Connections {
                            target: root
                            function onTabPathChanged() { grid.contentY = 0; grid.currentIndex = -1 }
                        }

                        // Ctrl+wheel resizes icons; it sits on the grid so it runs before the grid scrolls
                        WheelHandler {
                            parent: grid
                            target: null
                            acceptedModifiers: Qt.ControlModifier
                            property real zoomAccum: 0
                            onWheel: ev => {
                                zoomAccum += ev.angleDelta.y
                                if (Math.abs(zoomAccum) >= 120) {
                                    root.stepIconSize(zoomAccum > 0 ? 1 : -1)
                                    zoomAccum = 0
                                }
                            }
                        }

                        Keys.onPressed: event => {
                            const n = itemsModel.count
                            if (!n) return
                            let c = Math.max(0, currentIndex)
                            const ctrl = event.modifiers & Qt.ControlModifier
                            switch (event.key) {
                            case Qt.Key_Left:  c = Math.max(0, c - 1); break
                            case Qt.Key_Right: c = Math.min(n - 1, c + 1); break
                            case Qt.Key_Up:    if (c - cols >= 0) c -= cols; break
                            case Qt.Key_Down:  if (c + cols < n) c += cols; break
                            case Qt.Key_Home:  c = 0; break
                            case Qt.Key_End:   c = n - 1; break
                            case Qt.Key_Return:
                            case Qt.Key_Enter:
                                root.openItems(root.selectedIndices()); event.accepted = true; return
                            case Qt.Key_Delete:
                                if (!root.locked) root.trashItems(root.selectedIndices())
                                event.accepted = true; return
                            case Qt.Key_Escape:
                                root.clearSelection(); event.accepted = true; return
                            case Qt.Key_A:
                                if (ctrl) { root.selectAll(); event.accepted = true }
                                return
                            default:
                                return
                            }
                            event.accepted = true
                            if (event.modifiers & Qt.ShiftModifier) root.selectRange(c)
                            else root.selectOnly(c)
                            currentIndex = c
                            positionViewAtIndex(c, GridView.Contain)
                        }

                        delegate: Item {
                            id: del
                            required property int index
                            required property string fileName
                            required property string name
                            required property string iconName
                            required property string fallbackIcon
                            required property string path
                            required property string linkTarget
                            required property bool selected
                            width: grid.cellWidth
                            height: grid.cellHeight
                            z: ma.containsMouse ? 10 : 0
                            readonly property bool expanded: ma.containsMouse || (selected && root.selectedCount === 1)

                            Item {
                                id: body
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: root.itemWidth
                                height: parent.height - root.cfg.verticalGap

                                KSvg.FrameSvgItem {
                                    anchors { left: parent.left; right: parent.right; top: parent.top }
                                    height: Math.max(body.height, label.visible ? label.y + label.height + Kirigami.Units.smallSpacing : 0)
                                    imagePath: "widgets/viewitem"
                                    prefix: del.selected ? (ma.containsMouse ? ["selected+hover", "selected"] : "selected") : "hover"
                                    visible: del.selected || ma.containsMouse
                                }

                                Kirigami.Icon {
                                    id: icon
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: Kirigami.Units.smallSpacing * 1.5
                                    width: root.iconSize
                                    height: root.iconSize
                                    source: del.iconName
                                    fallback: del.fallbackIcon
                                    active: ma.containsMouse
                                    opacity: root.draggedNames.indexOf(del.fileName) >= 0 ? 0.4 : 1
                                }

                                PlasmaComponents.Label {
                                    id: label
                                    visible: root.cfg.showLabels
                                    anchors.top: icon.bottom
                                    anchors.topMargin: Kirigami.Units.smallSpacing
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: parent.width - Kirigami.Units.smallSpacing * 2
                                    text: del.name
                                    color: root.textColor
                                    style: root.textShadow ? Text.Raised : Text.Normal
                                    styleColor: Qt.rgba(0, 0, 0, 0.65)
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    elide: Text.ElideRight
                                    maximumLineCount: del.expanded ? 8 : root.cfg.labelLines
                                }

                                // carries the system drag, so icons can land on the desktop, another fence, Dolphin...
                                Item {
                                    id: dragProxy
                                    width: root.iconSize; height: root.iconSize
                                    Drag.active: ma.drag.active
                                    Drag.dragType: Drag.Automatic
                                    Drag.supportedActions: Qt.MoveAction | Qt.CopyAction | Qt.LinkAction
                                    Drag.proposedAction: Qt.MoveAction
                                    Drag.hotSpot.x: root.iconSize / 2
                                    Drag.hotSpot.y: root.iconSize / 2
                                    Drag.mimeData: ({ "text/uri-list": root.selectionRevision >= 0 ? root.urisOf(root.targetIndices(del.index)) : "" })
                                    Drag.onDragStarted: root.draggedNames = root.namesOf(root.targetIndices(del.index))
                                    Drag.onDragFinished: {
                                        x = 0; y = 0
                                        root.draggedNames = []
                                        // apply an internal reorder only now that the drag (and this delegate) is done
                                        if (root.pendingMove) pendingMoveTimer.start()
                                        if (root.rebuildAfterDrag) { root.rebuildAfterDrag = false; rebuildTimer.start() }
                                        refreshTimer.restart()
                                    }
                                }

                                MouseArea {
                                    id: ma
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                    drag.target: root.locked ? null : dragProxy
                                    cursorShape: root.singleClick ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    property bool selectOnRelease: false
                                    onPressed: mouse => {
                                        grid.forceActiveFocus()
                                        grid.currentIndex = del.index
                                        selectOnRelease = false
                                        if (mouse.button === Qt.LeftButton) {
                                            if (mouse.modifiers & Qt.ControlModifier) root.toggleSelected(del.index)
                                            else if (mouse.modifiers & Qt.ShiftModifier) root.selectRange(del.index)
                                            else if (!del.selected) root.selectOnly(del.index)
                                            else selectOnRelease = true
                                            icon.grabToImage(r => dragProxy.Drag.imageSource = r.url)
                                        } else if (mouse.button === Qt.RightButton && !del.selected) {
                                            root.selectOnly(del.index)
                                        }
                                    }
                                    onReleased: if (selectOnRelease && !drag.active) root.selectOnly(del.index)
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton) {
                                            itemMenu.indices = root.targetIndices(del.index)
                                            itemMenu.popup()
                                        } else if (mouse.button === Qt.MiddleButton) {
                                            root.openItems([del.index])
                                        } else if (root.singleClick && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                                            root.openItems([del.index])
                                        }
                                    }
                                    onDoubleClicked: mouse => {
                                        if (mouse.button === Qt.LeftButton && !root.singleClick) root.openItems([del.index])
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {   // rubber band
                        id: band
                        visible: false
                        color: root.withAlpha(Kirigami.Theme.highlightColor, 0.25)
                        border.color: Kirigami.Theme.highlightColor
                        radius: 2
                    }

                    Rectangle {   // insertion marker while arranging
                        visible: fence.dropPos >= 0
                        width: 3
                        radius: 1.5
                        color: Kirigami.Theme.highlightColor
                        height: grid.cellHeight - root.cfg.verticalGap
                        x: grid.x + (fence.dropPos % grid.cols) * grid.cellWidth - grid.contentX - 1
                        y: grid.y + Math.floor(fence.dropPos / grid.cols) * grid.cellHeight - grid.contentY
                    }

                    PlasmaComponents.Label {
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.largeSpacing
                        visible: root.ready && itemsModel.count === 0
                        text: root.locked ? i18n("This fence is locked") : i18n("Drag desktop icons here")
                        color: root.textColor
                        opacity: 0.6
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }

        DropArea {
            id: dropArea
            anchors.fill: frame

            // index of the tab under (x, y), or -1
            function tabIndexAt(x, y) {
                if (!tabBar.visible) return -1
                const p = tabBar.mapFromItem(dropArea, x, y)
                if (p.x < 0 || p.y < 0 || p.x >= tabBar.width || p.y >= tabBar.height) return -1
                return Math.min(root.tabs.length - 1, Math.floor(p.x / (tabBar.width / root.tabs.length)))
            }
            Timer {
                // hovering a dragged icon over a tab opens it (not for our own icons: their
                // delegates must stay alive until the drag ends)
                id: tabSwitchTimer
                interval: 600
                onTriggered: if (fence.dropTab >= 0 && !root.draggedNames.length) root.switchTab(root.tabs[fence.dropTab].id)
            }

            function updateDropPos(drag) {
                const t = tabIndexAt(drag.x, drag.y)
                if (t !== fence.dropTab) {
                    fence.dropTab = t
                    if (t >= 0) tabSwitchTimer.restart(); else tabSwitchTimer.stop()
                }
                if (t >= 0) { fence.dropPos = -1; return }
                const internal = root.draggedNames.length > 0
                if (root.collapsed || (!internal && root.cfg.sortMode !== 3)) { fence.dropPos = -1; return }
                const p = contentArea.mapFromItem(dropArea, drag.x, drag.y)
                fence.dropPos = fence.insertPosAt(p.x, p.y)
            }

            onEntered: drag => {
                if (!drag.hasUrls || root.locked) { drag.accepted = false; return }
                root.dropInside = true
                fence.dropHover = root.draggedNames.length === 0
                if (root.collapsed) root.peek = true
                peekClose.stop()
                updateDropPos(drag)
                drag.accept(Qt.MoveAction)
            }
            onPositionChanged: drag => updateDropPos(drag)
            onExited: {
                fence.dropHover = false
                fence.dropPos = -1
                fence.dropTab = -1
                tabSwitchTimer.stop()
                root.dropInside = false
                if (root.peek) peekClose.restart()
            }
            onDropped: drop => {
                const pos = fence.dropPos
                const t = tabIndexAt(drop.x, drop.y)
                fence.dropHover = false
                fence.dropPos = -1
                fence.dropTab = -1
                tabSwitchTimer.stop()
                root.dropInside = false
                if (root.peek) peekClose.restart()

                // dropped on another tab: the icons go into that tab
                const targetTab = t >= 0 && root.tabs[t].id !== root.currentTabId ? root.tabs[t].id : ""
                if (targetTab && root.draggedNames.length) {
                    root.moveToTab(root.draggedNames.map(n => root.tabPath + "/" + n), targetTab)
                    drop.accept(Qt.MoveAction)
                    return
                }

                if (root.draggedNames.length) {
                    // rearranging inside this fence
                    if (pos >= 0) root.pendingMove = { names: root.draggedNames.slice(), pos: pos }
                    drop.accept(Qt.MoveAction)
                    return
                }
                const urls = drop.urls.filter(u => {
                    const p = root.urlToPath(u)
                    return p.substring(0, p.lastIndexOf("/")) !== root.tabPath
                })
                if (!urls.length) { drop.accept(Qt.IgnoreAction); return }
                root.addUrls(urls, root.cfg.sortMode === 3 ? pos : -1, targetTab)
                drop.accept(Qt.MoveAction)
            }
        }

        // ---- menus -----------------------------------------------------------
        PlasmaComponents.Menu {
            id: itemMenu
            property var indices: []
            readonly property bool single: indices.length === 1
            readonly property bool isShortcut: single && indices[0] < itemsModel.count && itemsModel.get(indices[0]).linkTarget !== ""

            PlasmaComponents.MenuItem {
                text: itemMenu.single ? i18n("Open") : i18n("Open %1 Items", itemMenu.indices.length)
                icon.name: "document-open"
                onTriggered: root.openItems(itemMenu.indices)
            }
            PlasmaComponents.MenuItem {
                text: i18n("Open Original Location")
                icon.name: "document-open-folder"
                visible: itemMenu.isShortcut
                height: visible ? implicitHeight : 0
                onTriggered: root.showTarget(itemMenu.indices[0])
            }
            PlasmaComponents.MenuSeparator {}
            PlasmaComponents.MenuItem {
                text: i18n("Move Back to Desktop")
                icon.name: "user-desktop"
                enabled: !root.locked
                onTriggered: root.releaseItems(itemMenu.indices)
            }
            // "Move to <tab>" entries are inserted here (index 4 onwards)
            Instantiator {
                model: root.locked ? [] : root.tabs.filter(t => t.id !== root.currentTabId)
                delegate: PlasmaComponents.MenuItem {
                    required property var modelData
                    text: i18n("Move to “%1”", modelData.title)
                    icon.name: "tab-detach"
                    onTriggered: root.moveToTab(root.pathsOf(itemMenu.indices), modelData.id)
                }
                onObjectAdded: (i, o) => itemMenu.insertItem(4 + i, o)
                onObjectRemoved: (i, o) => itemMenu.removeItem(o)
            }
            PlasmaComponents.MenuItem {
                text: i18n("Move to Trash")
                icon.name: "user-trash"
                enabled: !root.locked
                onTriggered: root.trashItems(itemMenu.indices)
            }
            PlasmaComponents.MenuSeparator {}
            PlasmaComponents.MenuItem {
                text: i18n("Properties")
                icon.name: "document-properties"
                onTriggered: root.showProperties(itemMenu.indices)
            }
        }

        PlasmaComponents.Menu {
            id: tabMenu
            property string tabId: ""
            readonly property int tabIndex: root.tabs.findIndex(t => t.id === tabId)

            PlasmaComponents.MenuItem {
                text: i18n("Rename Tab…")
                icon.name: "edit-rename"
                onTriggered: { root.switchTab(tabMenu.tabId); root.startRename(tabMenu.tabId) }
            }
            PlasmaComponents.MenuItem {
                text: i18n("Move Left")
                icon.name: "go-previous"
                enabled: tabMenu.tabIndex > 0
                onTriggered: root.moveTab(tabMenu.tabId, -1)
            }
            PlasmaComponents.MenuItem {
                text: i18n("Move Right")
                icon.name: "go-next"
                enabled: tabMenu.tabIndex >= 0 && tabMenu.tabIndex < root.tabs.length - 1
                onTriggered: root.moveTab(tabMenu.tabId, 1)
            }
            PlasmaComponents.MenuItem {
                text: i18n("Add Tab")
                icon.name: "tab-new"
                onTriggered: root.addTab()
            }
            PlasmaComponents.MenuSeparator {}
            PlasmaComponents.MenuItem {
                text: i18n("Remove Tab (Icons Go to Desktop)")
                icon.name: "tab-close"
                enabled: root.tabs.length > 1 && !root.locked
                onTriggered: root.removeTab(tabMenu.tabId)
            }
            PlasmaComponents.MenuSeparator {}
            PlasmaComponents.MenuItem {
                text: i18n("Fence Options")
                icon.name: "configure"
                onTriggered: fenceMenu.popup()
            }
        }

        PlasmaComponents.Menu {
            id: fenceMenu

            PlasmaComponents.Menu {
                title: i18n("Arrange By")
                icon.name: "view-sort"
                CheckItem { text: i18n("Name");          on: root.cfg.sortMode === 0; onTriggered: root.cfg.sortMode = 0 }
                CheckItem { text: i18n("Type");          on: root.cfg.sortMode === 1; onTriggered: root.cfg.sortMode = 1 }
                CheckItem { text: i18n("Date Modified"); on: root.cfg.sortMode === 2; onTriggered: root.cfg.sortMode = 2 }
                CheckItem { text: i18n("Manual");        on: root.cfg.sortMode === 3; onTriggered: root.cfg.sortMode = 3 }
                PlasmaComponents.MenuSeparator {}
                CheckItem {
                    text: i18n("Descending"); enabled: root.cfg.sortMode !== 3
                    on: root.cfg.sortDescending; onTriggered: root.cfg.sortDescending = !root.cfg.sortDescending
                }
                CheckItem {
                    text: i18n("Folders First"); enabled: root.cfg.sortMode !== 3
                    on: root.cfg.foldersFirst; onTriggered: root.cfg.foldersFirst = !root.cfg.foldersFirst
                }
            }
            PlasmaComponents.Menu {
                id: sizeMenu
                title: i18n("Icon Size")
                icon.name: "zoom-in"
                Instantiator {
                    model: root.iconSizes
                    delegate: CheckItem {
                        required property int modelData
                        text: i18n("%1 px", modelData)
                        on: root.iconSize === modelData
                        onTriggered: root.cfg.iconSize = modelData
                    }
                    onObjectAdded: (i, o) => sizeMenu.insertItem(i, o)
                    onObjectRemoved: (i, o) => sizeMenu.removeItem(o)
                }
                PlasmaComponents.MenuSeparator {}
                CheckItem {
                    text: i18n("Show Labels")
                    on: root.cfg.showLabels
                    onTriggered: root.cfg.showLabels = !root.cfg.showLabels
                }
            }
            PlasmaComponents.MenuItem {
                text: i18n("Select All")
                icon.name: "edit-select-all"
                enabled: itemsModel.count > 0
                onTriggered: root.selectAll()
            }
            PlasmaComponents.MenuSeparator {}
            PlasmaComponents.MenuItem {
                text: root.hasTabs ? i18n("Rename Tab…") : i18n("Rename Fence…")
                icon.name: "edit-rename"
                onTriggered: root.startRename(root.hasTabs ? root.currentTabId : "")
            }
            PlasmaComponents.MenuItem {
                text: i18n("Add Tab")
                icon.name: "tab-new"
                onTriggered: root.addTab()
            }
            PlasmaComponents.MenuItem {
                text: root.cfg.rolledUp ? i18n("Unroll") : i18n("Roll Up")
                icon.name: root.cfg.rolledUp ? "arrow-down" : "arrow-up"
                enabled: root.cfg.showTitleBar
                onTriggered: root.setRolledUp(!root.cfg.rolledUp)
            }
            CheckItem {
                text: i18n("Lock Fence")
                icon.name: "object-locked"
                on: root.locked
                onTriggered: root.cfg.locked = !root.cfg.locked
            }
            PlasmaComponents.MenuSeparator {}
            PlasmaComponents.MenuItem {
                text: i18n("Open Fence Folder")
                icon.name: "folder-open"
                onTriggered: root.openFenceFolder()
            }
            PlasmaComponents.MenuItem {
                text: i18n("Return All Icons to Desktop")
                icon.name: "edit-undo"
                enabled: (itemsModel.count > 0 || root.hasTabs) && !root.locked
                onTriggered: root.releaseAll()
            }
            PlasmaComponents.MenuSeparator {}
            PlasmaComponents.MenuItem {
                text: i18n("Configure Fence…")
                icon.name: "configure"
                onTriggered: root.configure()
            }
            PlasmaComponents.MenuItem {
                text: i18n("Remove Fence")
                icon.name: "edit-delete-remove"
                onTriggered: root.removeFence()
            }
        }
    }
}
