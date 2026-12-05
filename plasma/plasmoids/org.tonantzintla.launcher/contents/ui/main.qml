pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.taskmanager as TaskManager
import org.kde.plasma.private.kicker as Kicker
import org.kde.plasma.private.sessions as Sessions

PlasmoidItem {
    id: root

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    switchWidth: 420
    switchHeight: 360

    property date now: new Date()
    property string searchText: ""
    property int selectedCategory: 0
    property int displayedCategory: 0
    property int pendingCategory: 0
    property int selectedAppIndex: -1
    property int orbitPage: 0
    property int displayedOrbitPage: 0
    property int pendingOrbitPage: 0
    property int filteredRevision: 0
    property bool orbitalMode: true
    property real cursorNormX: 0.0
    property real cursorNormY: 0.0
    property real orbitPhase: 0.0
    property real innerOrbitPhase: 0.0
    property real outerOrbitPhase: 0.0
    property real typingEnergy: 0.0
    property real orbitBloom: 1.0
    property bool slingshotRunning: false
    property int slingshotStage: 0
    property real slingshotExit: 0.0
    property real slingshotArrival: 1.0
    property real slingshotStartInnerPhase: 0.0
    property real slingshotStartOuterPhase: 0.0
    property real slingshotStartBloom: 1.0
    property bool slingshotQueued: false
    property bool mathCopied: false
    property var categories: []

    readonly property bool motionEnabled: Kirigami.Units.longDuration > 0
    function motionDuration(ms) {
        return motionEnabled ? Math.max(1, Math.round(ms * (Kirigami.Units.longDuration / 200.0))) : 0;
    }
    function positiveAngle(value) {
        const turn = Math.PI * 2;
        return ((value % turn) + turn) % turn;
    }
    function cubicPoint(p0, p1, p2, p3, t) {
        const inv = 1.0 - t;
        return inv * inv * inv * p0
            + 3.0 * inv * inv * t * p1
            + 3.0 * inv * t * t * p2
            + t * t * t * p3;
    }

    // The planet at the center of the stage. "theme" follows the planet the theme is
    // wearing; the widget's own settings can pick any of the eight instead.
    readonly property var planets: [{"id": "mercury", "name": "Mercury", "size": 0.84, "glow": "#d1c4b2"}, {"id": "venus", "name": "Venus", "size": 0.96, "glow": "#ffdb8f"}, {"id": "earth", "name": "Earth", "size": 1.0, "glow": "#6bb2ff"}, {"id": "mars", "name": "Mars", "size": 0.88, "glow": "#fa9e6b"}, {"id": "jupiter", "name": "Jupiter", "size": 1.08, "glow": "#facc99"}, {"id": "saturn", "name": "Saturn", "size": 0.84, "glow": "#fce09e"}, {"id": "uranus", "name": "Uranus", "size": 1.0, "glow": "#9ef5ff"}, {"id": "neptune", "name": "Neptune", "size": 0.98, "glow": "#669eff"}]
    // The Plasma Style carries the theme's planet as an element named after it. A
    // planet switch reloads the style, so it reaches a running launcher without
    // restarting the shell. Any other Plasma Style has no such element: Uranus.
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
    readonly property string themePlanet: stylePlanet(planetMarker.revision)
    readonly property int planetIndex: {
        const chosen = Plasmoid.configuration.planet;
        const wanted = (!chosen || chosen === "theme") ? themePlanet : chosen;
        for (let i = 0; i < planets.length; i++) {
            if (planets[i].id === wanted) return i;
        }
        return 6;
    }
    readonly property var planet: planets[planetIndex]

    readonly property color accentColor: Kirigami.Theme.focusColor
    function linChannel(c) { return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }
    function contrastFor(col) {
        return (0.2126 * linChannel(col.r) + 0.7152 * linChannel(col.g) + 0.0722 * linChannel(col.b)) > 0.34 ? "#101016" : "#f8f7fc";
    }
    readonly property color accentFg: contrastFor(accentColor)
    // JetBrains Mono when it is installed; otherwise the system fixed-width font, so digits never shift.
    readonly property string monoFamily: Qt.fontFamilies().indexOf("JetBrains Mono") >= 0
        ? "JetBrains Mono"
        : Kirigami.Theme.fixedWidthFont.family

    readonly property real lunarCycle: {
        const refMs = Date.UTC(2000, 0, 6, 18, 14, 0);
        const days = (now.getTime() - refMs) / 86400000.0;
        const synodic = 29.53058867;
        let phase = (days % synodic) / synodic;
        if (phase < 0) phase += 1.0;
        return phase;
    }
    // The disc only changes visibly every few hours; repaint on that step, not every second.
    readonly property int moonStep: Math.round(lunarCycle * 240)

    // Safe arithmetic-only evaluator (no eval/Function)
    function evalSafeMath(expr) {
        const trimmed = (expr || "").trim();
        if (trimmed.length < 3 || trimmed.length > 64) return "";
        if (!/^[0-9+\-*/().\s%^]+$/.test(trimmed)) return "";
        if (!/[+\-*/%^]/.test(trimmed)) return "";
        try {
            const tokens = trimmed.match(/\d+(?:\.\d+)?|[+\-*/()%^]/g);
            if (!tokens || tokens.length === 0) return "";
            let pos = 0;
            function peek() { return pos < tokens.length ? tokens[pos] : ""; }
            function take() { return tokens[pos++]; }
            function parseExpr() {
                let left = parseTerm();
                while (peek() === "+" || peek() === "-") {
                    const op = take();
                    const right = parseTerm();
                    left = op === "+" ? left + right : left - right;
                }
                return left;
            }
            function parseTerm() {
                let left = parsePow();
                while (peek() === "*" || peek() === "/" || peek() === "%") {
                    const op = take();
                    const right = parsePow();
                    if ((op === "/" || op === "%") && right === 0) return NaN;
                    left = op === "*" ? left * right : (op === "/" ? left / right : left % right);
                }
                return left;
            }
            function parsePow() {
                let base = parseUnary();
                if (peek() === "^") {
                    take();
                    base = Math.pow(base, parsePow());
                }
                return base;
            }
            function parseUnary() {
                if (peek() === "-") { take(); return -parsePow(); }
                if (peek() === "+") { take(); return parseUnary(); }
                if (peek() === "(") {
                    take();
                    const val = parseExpr();
                    if (take() !== ")") return NaN;
                    return val;
                }
                const tok = take();
                return tok === undefined ? NaN : Number(tok);
            }
            const value = parseExpr();
            if (pos !== tokens.length || !isFinite(value)) return "";
            return String(Math.round(value * 1000000) / 1000000);
        } catch (e) {
            return "";
        }
    }
    readonly property string mathResult: evalSafeMath(searchText)

    TextEdit {
        id: clipHelper
        visible: false
    }

    Timer {
        id: copiedResetTimer
        interval: 1200
        repeat: false
        onTriggered: root.mathCopied = false
    }

    NumberAnimation {
        id: bloomAnim
        target: root
        property: "orbitBloom"
        from: 0.0
        to: 1.0
        duration: root.motionDuration(460)
        easing.type: Easing.OutBack
        easing.overshoot: 0.85
    }

    // Parallax-inspired two-stage orbital slingshot: accelerate old apps off their
    // ring tangent, swap categories/pages offscreen, then sweep new apps into orbit.
    NumberAnimation {
        id: slingshotExitAnim
        target: root
        property: "slingshotExit"
        from: 0.0
        to: 1.0
        duration: root.motionDuration(460)
        easing.type: Easing.InCubic
        onFinished: {
            if (root.slingshotRunning && root.slingshotStage === 1) {
                root.swapSlingshotToArrival();
            }
        }
    }

    NumberAnimation {
        id: slingshotArrivalAnim
        target: root
        property: "slingshotArrival"
        from: 0.0
        to: 1.0
        duration: root.motionDuration(680)
        easing.type: Easing.InOutQuad
        onFinished: {
            if (root.slingshotRunning && root.slingshotStage === 2) {
                root.finishSlingshot();
            }
        }
    }

    function triggerOrbitBloom() {
        if (!motionEnabled) {
            bloomAnim.stop();
            orbitBloom = 1.0;
            return;
        }
        bloomAnim.restart();
    }

    function copyMathResult() {
        if (!mathResult) return;
        clipHelper.text = mathResult;
        clipHelper.selectAll();
        clipHelper.copy();
        mathCopied = true;
        copiedResetTimer.restart();
    }

    Timer {
        interval: 1000
        running: root.expanded
        repeat: true
        onTriggered: root.now = new Date()
    }

    // Native VSync FrameAnimation for buttery 60-144Hz GPU shader motion
    FrameAnimation {
        running: root.expanded
        onTriggered: {
            const dt = Math.min(0.05, Math.max(0.001, frameTime));
            const step = dt * (0.34 + root.typingEnergy * 1.45);
            root.orbitPhase = (root.orbitPhase + step) % 628.3185;
            if (!root.slingshotRunning) {
                root.innerOrbitPhase = root.positiveAngle(root.innerOrbitPhase + step * 0.055);
                root.outerOrbitPhase = root.positiveAngle(root.outerOrbitPhase - step * 0.036);
            }
            if (root.typingEnergy > 0.004) root.typingEnergy *= Math.pow(0.08, dt);
            else root.typingEnergy = 0.0;
        }
    }

    Sessions.SessionManagement {
        id: sessions
    }

    // Quick actions open the user's own default apps through the task manager. Nothing passes through a shell.
    readonly property var quickActions: [
        { icon: "system-file-manager", url: "preferred://filemanager", tip: "Files" },
        { icon: "utilities-terminal", url: "preferred://terminal", tip: "Terminal" },
        { icon: "internet-web-browser", url: "preferred://browser", tip: "Browser" },
        { icon: "preferences-system", url: "applications:systemsettings.desktop", tip: "Settings" }
    ]

    TaskManager.TasksModel {
        id: quickTasks
        launcherList: root.quickActions.map(function(action) { return action.url; })
        separateLaunchers: true
        launchInPlace: false
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortDisabled
    }

    function runQuickAction(slot) {
        let row = -1;
        let launchers = 0;
        for (let i = 0; i < quickTasks.count; i++) {
            if (!quickTasks.data(quickTasks.makeModelIndex(i), TaskManager.AbstractTasksModel.IsLauncher)) continue;
            if (launchers === slot) row = i;
            launchers++;
        }
        // Slots are positional, so they are only trusted when every default app resolved.
        if (row < 0 || launchers !== quickActions.length) return;
        quickTasks.requestNewInstance(quickTasks.makeModelIndex(row));
        root.expanded = false;
    }

    Kicker.RootModel {
        id: rootModel
        autoPopulate: true
        showAllApps: true
        showAllAppsCategorized: false
        showRecentApps: true
        showRecentDocs: false
        showRecentFolders: false
        showPowerSession: false
        appNameFormat: 0
        Component.onCompleted: {
            refresh();
            root.rebuildCategories();
        }
        onCountChanged: root.rebuildCategories()
        onRowsInserted: root.rebuildCategories()
        onRowsRemoved: root.rebuildCategories()
        onModelReset: root.rebuildCategories()
    }

    // Map each category directly to its own AppsModel reference so labels and apps never desync
    function rebuildCategories() {
        const shortMap = {
            "Recent Applications": "Recent",
            "All Applications": "All",
            "Development": "Dev",
            "Education": "Edu",
            "Games": "Games",
            "Graphics": "Graphics",
            "Internet": "Web",
            "Multimedia": "Media",
            "Office": "Office",
            "System": "System",
            "Utilities": "Utils"
        };
        const skip = { "Help": true, "Wine": true, "Lost & Found": true };
        const list = [];
        for (let i = 0; i < rootModel.count; i++) {
            const sub = rootModel.modelForRow(i);
            if (!sub || sub.count <= 0) continue;
            const raw = String(rootModel.data(rootModel.index(i, 0), Qt.DisplayRole) || "");
            if (!raw) continue;
            const low = raw.toLowerCase();
            if (low.indexOf("file") >= 0 || low.indexOf("document") >= 0 || low.indexOf("folder") >= 0) continue;
            if (skip[raw]) continue;
            const isAll = (sub.description === "KICKER_ALL_MODEL" || raw === "All Applications");
            const label = isAll ? "All" : (shortMap[raw] || raw);
            list.push({ model: sub, label: label, isAll: isAll });
        }
        categories = list;
        if (selectedCategory >= list.length) selectedCategory = 0;
        if (displayedCategory >= list.length) displayedCategory = 0;
        if (pendingCategory >= list.length) pendingCategory = 0;
        if (!slingshotRunning) {
            displayedCategory = selectedCategory;
            pendingCategory = selectedCategory;
            rebuildFiltered(false);
        }
    }

    readonly property var displayedSourceModel: {
        if (categories.length === 0) return null;
        const idx = Math.max(0, Math.min(categories.length - 1, displayedCategory));
        return categories[idx].model;
    }

    readonly property var allAppsModel: {
        for (let i = 0; i < categories.length; i++) {
            if (categories[i].isAll) return categories[i].model;
        }
        return categories.length > 0 ? categories[0].model : null;
    }

    ListModel { id: filteredApps }

    readonly property int orbitPageSize: 12
    readonly property int orbitPageCount: Math.max(1, Math.ceil(filteredApps.count / orbitPageSize))

    function rebuildFiltered(preservePage) {
        filteredApps.clear();
        const q = searchText.trim().toLowerCase();
        const source = q.length > 0 ? allAppsModel : displayedSourceModel;
        if (!source) {
            filteredRevision += 1;
            return;
        }
        const n = source.count;
        const ranked = [];
        for (let i = 0; i < n; i++) {
            const idx = source.index(i, 0);
            const name = String(source.data(idx, Qt.DisplayRole) || "");
            const dec = source.data(idx, Qt.DecorationRole);
            const desc = String(source.data(idx, Qt.UserRole + 1) || "");
            if (!name) continue;
            if (q.length === 0) {
                ranked.push({ score: 0, origRow: i, name: name, icon: dec ? String(dec) : "application-x-executable", desc: desc });
            } else {
                const lname = name.toLowerCase();
                const ldesc = desc.toLowerCase();
                let score = -1;
                if (lname === q) score = 100;
                else if (lname.startsWith(q)) score = 80;
                else if (lname.indexOf(q) >= 0) score = 60;
                else if (ldesc.indexOf(q) >= 0) score = 35;
                else {
                    let qi = 0;
                    for (let ci = 0; ci < lname.length && qi < q.length; ci++) {
                        if (lname[ci] === q[qi]) qi++;
                    }
                    if (qi === q.length) score = 20;
                }
                if (score > 0) {
                    ranked.push({ score: score, origRow: i, name: name, icon: dec ? String(dec) : "application-x-executable", desc: desc });
                }
            }
        }
        if (q.length > 0) {
            ranked.sort(function(a, b) { return b.score - a.score || a.name.localeCompare(b.name); });
        }
        const limit = q.length > 0 ? Math.min(ranked.length, 32) : Math.min(ranked.length, 200);
        for (let k = 0; k < limit; k++) {
            filteredApps.append(ranked[k]);
        }
        const maxPage = Math.max(0, Math.ceil(filteredApps.count / orbitPageSize) - 1);
        if (preservePage) {
            orbitPage = Math.max(0, Math.min(maxPage, orbitPage));
            displayedOrbitPage = Math.max(0, Math.min(maxPage, displayedOrbitPage));
        } else {
            orbitPage = 0;
            displayedOrbitPage = 0;
        }
        selectedAppIndex = q.length > 0 && filteredApps.count > 0 ? 0 : -1;
        filteredRevision += 1;
    }

    function displayedPageItemCount() {
        const start = displayedOrbitPage * orbitPageSize;
        return Math.max(0, Math.min(orbitPageSize, filteredApps.count - start));
    }

    function selectCategory(catIdx) {
        if (catIdx < 0 || catIdx >= categories.length) return;
        const targetChanged = slingshotRunning
            ? (catIdx !== pendingCategory || pendingOrbitPage !== 0)
            : (catIdx !== selectedCategory || displayedCategory !== catIdx || orbitPage !== 0);
        if (!targetChanged) return;

        selectedCategory = catIdx;
        pendingCategory = catIdx;
        pendingOrbitPage = 0;
        orbitPage = 0;
        typingEnergy = 0.85;

        if (!orbitalMode || !expanded || searchText.trim().length > 0 || !motionEnabled) {
            commitSlingshotImmediate();
            return;
        }
        triggerSlingshot();
    }

    function selectOrbitPage(pageIdx) {
        if (orbitPageCount <= 1) return;
        const clamped = ((pageIdx % orbitPageCount) + orbitPageCount) % orbitPageCount;
        const targetChanged = slingshotRunning
            ? (clamped !== pendingOrbitPage || pendingCategory !== selectedCategory)
            : (clamped !== orbitPage || clamped !== displayedOrbitPage);
        if (!targetChanged) return;

        orbitPage = clamped;
        pendingCategory = selectedCategory;
        pendingOrbitPage = clamped;
        typingEnergy = 0.72;

        if (!orbitalMode || !expanded || searchText.trim().length > 0 || !motionEnabled) {
            commitSlingshotImmediate();
            return;
        }
        triggerSlingshot();
    }

    function triggerSlingshot() {
        selectedAppIndex = -1;
        if (slingshotRunning) {
            if (slingshotStage === 1) {
                // Already flinging old apps out; Stage 2 will automatically pull in pendingCategory/pendingOrbitPage.
                slingshotQueued = false;
                return;
            }
            if (slingshotStage === 2) {
                if (slingshotArrival < 0.18) {
                    // Barely entered viewport; redirect the incoming stream immediately.
                    slingshotArrivalAnim.stop();
                    slingshotQueued = false;
                    swapSlingshotToArrival();
                } else {
                    slingshotQueued = true;
                }
                return;
            }
        }
        startSlingshotExit();
    }

    function startSlingshotExit() {
        bloomAnim.stop();
        slingshotQueued = false;
        if (displayedPageItemCount() <= 0) {
            slingshotRunning = true;
            swapSlingshotToArrival();
            return;
        }
        slingshotStartBloom = Math.max(0.0, Math.min(1.0, orbitBloom));
        orbitBloom = 1.0;
        slingshotStartInnerPhase = positiveAngle(innerOrbitPhase);
        slingshotStartOuterPhase = positiveAngle(outerOrbitPhase);
        slingshotRunning = true;
        slingshotStage = 1;
        slingshotExit = 0.0;
        slingshotArrival = 1.0;
        slingshotExitAnim.restart();
    }

    function swapSlingshotToArrival() {
        const categoryChanged = displayedCategory !== pendingCategory;
        slingshotStage = 2;
        slingshotExit = 0.0;
        slingshotArrival = 0.0;
        orbitBloom = 1.0;
        displayedCategory = pendingCategory;
        if (categoryChanged) {
            rebuildFiltered(false);
        }
        const maxPage = Math.max(0, orbitPageCount - 1);
        const clamped = Math.max(0, Math.min(maxPage, pendingOrbitPage));
        orbitPage = clamped;
        displayedOrbitPage = clamped;
        pendingOrbitPage = clamped;
        selectedAppIndex = -1;
        typingEnergy = Math.max(typingEnergy, 0.75);
        if (displayedPageItemCount() <= 0) {
            finishSlingshot();
            return;
        }
        slingshotArrivalAnim.restart();
    }

    function finishSlingshot() {
        const items = displayedPageItemCount();
        const innerCount = Math.min(5, Math.max(1, items));
        const innerStep = (Math.PI * 2) / innerCount;
        innerOrbitPhase = positiveAngle(Math.PI + innerStep);
        outerOrbitPhase = positiveAngle(Math.PI - 0.28);
        slingshotStage = 0;
        slingshotExit = 0.0;
        slingshotArrival = 1.0;
        if (slingshotQueued && (pendingCategory !== displayedCategory || pendingOrbitPage !== displayedOrbitPage)) {
            slingshotQueued = false;
            startSlingshotExit();
            return;
        }
        slingshotQueued = false;
        slingshotRunning = false;
    }

    function commitSlingshotImmediate() {
        slingshotExitAnim.stop();
        slingshotArrivalAnim.stop();
        const needRebuild = displayedCategory !== selectedCategory;
        slingshotRunning = false;
        slingshotStage = 0;
        slingshotQueued = false;
        slingshotExit = 0.0;
        slingshotArrival = 1.0;
        orbitBloom = 1.0;
        displayedCategory = selectedCategory;
        pendingCategory = selectedCategory;
        if (needRebuild) {
            rebuildFiltered(false);
        }
        const maxPage = Math.max(0, orbitPageCount - 1);
        const clamped = Math.max(0, Math.min(maxPage, orbitPage));
        orbitPage = clamped;
        displayedOrbitPage = clamped;
        pendingOrbitPage = clamped;
    }

    function launchAt(listIdx) {
        if (slingshotRunning) commitSlingshotImmediate();
        if (filteredApps.count === 0 && mathResult.length > 0) {
            copyMathResult();
            return;
        }
        if (listIdx < 0 || listIdx >= filteredApps.count) return;
        const item = filteredApps.get(listIdx);
        const source = searchText.trim().length > 0 ? allAppsModel : displayedSourceModel;
        if (source) {
            source.trigger(item.origRow, "", null);
            root.expanded = false;
            root.searchText = "";
        }
    }

    onExpandedChanged: {
        if (root.expanded) {
            slingshotExitAnim.stop();
            slingshotArrivalAnim.stop();
            slingshotRunning = false;
            slingshotStage = 0;
            slingshotQueued = false;
            slingshotExit = 0.0;
            slingshotArrival = 1.0;
            displayedCategory = selectedCategory;
            pendingCategory = selectedCategory;
            orbitPage = 0;
            displayedOrbitPage = 0;
            pendingOrbitPage = 0;
            root.now = new Date();
            root.mathCopied = false;
            rootModel.refresh();
            root.rebuildCategories();
            root.triggerOrbitBloom();
        } else {
            commitSlingshotImmediate();
            root.searchText = "";
            root.selectedAppIndex = -1;
            root.orbitPage = 0;
            root.displayedOrbitPage = 0;
            root.pendingOrbitPage = 0;
            root.mathCopied = false;
        }
    }
    onOrbitalModeChanged: {
        if (!orbitalMode && slingshotRunning) commitSlingshotImmediate();
    }
    onMotionEnabledChanged: {
        if (!motionEnabled && slingshotRunning) commitSlingshotImmediate();
    }
    onSelectedAppIndexChanged: {
        // Arrow keys can walk past the twelve visible nodes; bring the orbit page along.
        if (!slingshotRunning && orbitalMode && selectedAppIndex >= 0 && searchText.trim().length === 0) {
            const page = Math.floor(selectedAppIndex / orbitPageSize);
            if (page !== orbitPage || page !== displayedOrbitPage) {
                orbitPage = page;
                displayedOrbitPage = page;
                pendingOrbitPage = page;
            }
        }
    }
    onSearchTextChanged: {
        if (slingshotRunning) commitSlingshotImmediate();
        typingEnergy = 1.0;
        mathCopied = false;
        rebuildFiltered(false);
    }

    // Top-bar Wabi Sabi Black Hole trigger with smooth VSync orbiting satellite on hover/open
    compactRepresentation: Item {
        id: triggerRoot
        Layout.minimumWidth: 34
        Layout.preferredWidth: 34
        Layout.maximumWidth: 34
        Layout.fillHeight: true

        property real miniAngle: 0.0
        FrameAnimation {
            running: triggerMouse.containsMouse || root.expanded
            onTriggered: triggerRoot.miniAngle = (triggerRoot.miniAngle + frameTime * 2.6) % 6.2831853
        }

        Rectangle {
            id: triggerPill
            anchors.centerIn: parent
            width: 30
            height: 26
            radius: 8
            color: root.expanded
                ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.18)
                : (triggerMouse.containsMouse ? Kirigami.Theme.alternateBackgroundColor : "transparent")
            Behavior on color { ColorAnimation { duration: 150 } }

            // The mark is drawn from the Plasma Style, which carries it in the planet's
            // color. A planet switch reloads the style, so the button follows it while
            // the shell keeps running. Any other Plasma Style has no such image, and
            // the installed icon is shown instead.
            Item {
                id: triggerMark
                anchors.centerIn: parent
                width: 20
                height: 20
                scale: triggerMouse.pressed ? 0.90 : (triggerMouse.containsMouse || root.expanded ? 1.10 : 1.0)
                Behavior on scale { SpringAnimation { spring: 5.5; damping: 0.36 } }

                KSvg.Svg {
                    id: styleMark
                    imagePath: "widgets/tonantzintla-mark"
                }
                KSvg.SvgItem {
                    // Kirigami.Icon draws at the nearest standard icon size inside
                    // its box; the style's mark is drawn at that same size.
                    anchors.centerIn: parent
                    width: Kirigami.Units.iconSizes.roundedIconSize(Math.min(parent.width, parent.height))
                    height: width
                    visible: styleMark.fromCurrentImageSet
                    svg: styleMark
                }
                Kirigami.Icon {
                    anchors.fill: parent
                    visible: !styleMark.fromCurrentImageSet
                    source: "tonantzintla-mark"
                }
            }

            Rectangle {
                visible: triggerMouse.containsMouse || root.expanded
                width: 4
                height: 4
                radius: 2
                color: root.accentColor
                x: triggerPill.width * 0.5 + Math.cos(triggerRoot.miniAngle) * 11 - 2
                y: triggerPill.height * 0.5 + Math.sin(triggerRoot.miniAngle) * 7 - 2
            }

            MouseArea {
                id: triggerMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.expanded = !root.expanded
            }
        }
    }

    // UNIFIED, BORDERLESS GLSL 3D PLANET ORBITAL CONSTELLATION LAUNCHER
    fullRepresentation: Item {
        id: deck
        implicitWidth: 744
        implicitHeight: 556
        Layout.minimumWidth: 680
        Layout.minimumHeight: 500
        Layout.preferredWidth: 744
        Layout.preferredHeight: 556

        onVisibleChanged: {
            if (deck.visible) {
                searchField.forceActiveFocus();
                root.rebuildCategories();
                root.triggerOrbitBloom();
                footerMoon.requestPaint();
            }
        }

        Connections {
            target: root
            function onSelectedAppIndexChanged() {
                if (deck.visible && !root.orbitalMode && root.selectedAppIndex >= 0) {
                    appGrid.positionViewAtIndex(root.selectedAppIndex, GridView.Contain);
                }
                if (deck.visible && root.searchText.trim().length > 0 && root.selectedAppIndex >= 0) {
                    searchList.positionViewAtIndex(root.selectedAppIndex, ListView.Contain);
                }
            }
            function onMoonStepChanged() {
                if (deck.visible) footerMoon.requestPaint();
            }
        }

        HoverHandler {
            onPointChanged: {
                root.cursorNormX = (point.position.x / Math.max(1, deck.width) - 0.5) * 2.0;
                root.cursorNormY = (point.position.y / Math.max(1, deck.height) - 0.5) * 2.0;
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            // ------------------------------------------------------------
            // TOP BAR: WHISPER-CLEAN SEARCH + MINIMAL ICON MODE SWITCHER
            // ------------------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 11
                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.045)
                    border.width: 1
                    border.color: root.searchText.length > 0
                        ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.54)
                        : (searchField.activeFocus
                            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.24)
                            : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.05))
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 10

                        Kirigami.Icon {
                            Layout.preferredWidth: 15
                            Layout.preferredHeight: 15
                            source: "search"
                            isMask: true
                            color: searchField.activeFocus ? root.accentColor : Kirigami.Theme.disabledTextColor
                        }

                        QQC2.TextField {
                            id: searchField
                            Layout.fillWidth: true
                            text: root.searchText
                            onTextChanged: root.searchText = text
                            placeholderText: "Search"
                            placeholderTextColor: Kirigami.Theme.disabledTextColor
                            color: Kirigami.Theme.textColor
                            font.family: root.monoFamily
                            font.pixelSize: 13
                            background: Item {}
                            selectByMouse: true
                            Keys.onEscapePressed: {
                                if (text.length > 0) text = "";
                                else root.expanded = false;
                            }
                            Keys.onReturnPressed: root.launchAt(root.selectedAppIndex >= 0 ? root.selectedAppIndex : 0)
                            Keys.onEnterPressed: root.launchAt(root.selectedAppIndex >= 0 ? root.selectedAppIndex : 0)
                            Keys.onDownPressed: {
                                const step = (root.searchText.trim().length > 0 || root.orbitalMode) ? 1 : 4;
                                const next = root.selectedAppIndex < 0 ? 0 : root.selectedAppIndex + step;
                                root.selectedAppIndex = Math.min(Math.max(0, filteredApps.count - 1), next);
                            }
                            Keys.onUpPressed: {
                                const step = (root.searchText.trim().length > 0 || root.orbitalMode) ? 1 : 4;
                                root.selectedAppIndex = Math.max(0, root.selectedAppIndex - step);
                            }
                            Keys.onRightPressed: {
                                if (root.searchText.trim().length === 0) {
                                    const next = root.selectedAppIndex < 0 ? 0 : root.selectedAppIndex + 1;
                                    root.selectedAppIndex = Math.min(Math.max(0, filteredApps.count - 1), next);
                                }
                            }
                            Keys.onLeftPressed: {
                                if (root.searchText.trim().length === 0) {
                                    root.selectedAppIndex = Math.max(0, root.selectedAppIndex - 1);
                                }
                            }
                        }

                        // Instant calculator readout inline right inside search pill (click to copy)
                        Rectangle {
                            visible: root.mathResult.length > 0
                            Layout.preferredWidth: calcLbl.implicitWidth + 16
                            Layout.preferredHeight: 24
                            radius: 7
                            color: root.accentColor
                            scale: calcPillMouse.pressed ? 0.94 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            Text {
                                id: calcLbl
                                anchors.centerIn: parent
                                text: root.mathCopied ? "Copied" : ("= " + root.mathResult)
                                color: root.accentFg
                                font.family: root.monoFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                id: calcPillMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.copyMathResult()
                            }
                        }

                        // Subtle clear button
                        Kirigami.Icon {
                            visible: root.searchText.length > 0
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            source: "edit-clear"
                            isMask: true
                            color: clearMouse.containsMouse ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
                            MouseArea {
                                id: clearMouse
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: searchField.text = ""
                            }
                        }
                    }
                }

                // Minimal icon-only Orbital / Grid toggle with sliding spring pill
                Rectangle {
                    Layout.preferredWidth: 74
                    Layout.preferredHeight: 40
                    radius: 11
                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.045)

                    // Sliding active highlight pill driven by SpringAnimation
                    Rectangle {
                        y: 4
                        x: root.orbitalMode ? 4 : 38
                        width: 32
                        height: 32
                        radius: 8
                        color: root.accentColor
                        Behavior on x { SpringAnimation { spring: 6.0; damping: 0.44; epsilon: 0.2 } }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 4

                        // Orbital mode geometric icon (concentric ring + dot)
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Item {
                                anchors.centerIn: parent
                                width: 14; height: 14
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 12; height: 12; radius: 6
                                    color: "transparent"
                                    border.width: 1.5
                                    border.color: root.orbitalMode ? root.accentFg : (orbitToggleMouse.containsMouse ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor)
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 4; height: 4; radius: 2
                                    color: root.orbitalMode ? root.accentFg : (orbitToggleMouse.containsMouse ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor)
                                }
                            }
                            QQC2.ToolTip.visible: orbitToggleMouse.containsMouse
                            QQC2.ToolTip.delay: 450
                            QQC2.ToolTip.text: "Orbit"
                            MouseArea {
                                id: orbitToggleMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!root.orbitalMode) {
                                        root.orbitalMode = true;
                                        root.triggerOrbitBloom();
                                    }
                                }
                            }
                        }

                        // Grid mode geometric icon (2x2 clean dots)
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Grid {
                                anchors.centerIn: parent
                                columns: 2
                                spacing: 3
                                Repeater {
                                    model: 4
                                    Rectangle {
                                        width: 4; height: 4; radius: 1.5
                                        color: !root.orbitalMode ? root.accentFg : (gridToggleMouse.containsMouse ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor)
                                    }
                                }
                            }
                            QQC2.ToolTip.visible: gridToggleMouse.containsMouse
                            QQC2.ToolTip.delay: 450
                            QQC2.ToolTip.text: "Grid"
                            MouseArea {
                                id: gridToggleMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.orbitalMode = false
                            }
                        }
                    }
                }
            }

            // ------------------------------------------------------------
            // SINGLE-ROW BORDERLESS CATEGORY PILLS WITH SPRING-GLIDING INDICATOR
            // ------------------------------------------------------------
            Flickable {
                visible: root.searchText.trim().length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                contentWidth: Math.max(width, catRow.implicitWidth)
                contentHeight: 28
                clip: true
                interactive: catRow.implicitWidth > width
                boundsBehavior: Flickable.StopAtBounds

                Item {
                    width: catRow.implicitWidth
                    height: 28
                    x: Math.max(0, (parent.width - width) * 0.5)

                    // Spring-gliding lavender active category capsule
                    Rectangle {
                        id: catHighlight
                        visible: root.categories.length > 0 && root.selectedCategory >= 0 && root.selectedCategory < catRepeater.count
                        readonly property Item activeItem: (root.selectedCategory >= 0 && root.selectedCategory < catRepeater.count)
                            ? catRepeater.itemAt(root.selectedCategory)
                            : null
                        x: activeItem ? activeItem.x : 0
                        y: 0
                        width: activeItem ? activeItem.width : 0
                        height: 28
                        radius: 8
                        color: root.accentColor
                        Behavior on x { SpringAnimation { spring: 6.2; damping: 0.44; epsilon: 0.2 } }
                        Behavior on width { SpringAnimation { spring: 6.2; damping: 0.44; epsilon: 0.2 } }
                    }

                    Row {
                        id: catRow
                        spacing: 4

                        Repeater {
                            id: catRepeater
                            model: root.categories
                            Rectangle {
                                id: catPill
                                required property int index
                                required property var modelData
                                readonly property bool active: index === root.selectedCategory
                                width: catLbl.implicitWidth + 18
                                height: 28
                                radius: 8
                                color: (!active && catMouse.containsMouse)
                                    ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.065)
                                    : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    id: catLbl
                                    anchors.centerIn: parent
                                    text: catPill.modelData.label
                                    color: catPill.active ? root.accentFg : (catMouse.containsMouse ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor)
                                    font.family: root.monoFamily
                                    font.pixelSize: 12
                                    font.weight: catPill.active ? Font.Bold : Font.Medium
                                }
                                MouseArea {
                                    id: catMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectCategory(catPill.index)
                                }
                            }
                        }
                    }
                }
            }

            // ------------------------------------------------------------
            // UNIFIED BORDERLESS HERO STAGE: GLSL 3D RAY-SHADED PLANET CONSTELLATION
            // ------------------------------------------------------------
            Item {
                id: orbitStage
                visible: root.searchText.trim().length === 0 && root.orbitalMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                readonly property int pageStart: root.displayedOrbitPage * root.orbitPageSize
                readonly property int pageItems: Math.max(0, Math.min(root.orbitPageSize, filteredApps.count - pageStart))
                readonly property bool hasLock: !root.slingshotRunning && root.selectedAppIndex >= pageStart && root.selectedAppIndex < pageStart + pageItems
                readonly property real captureOmega: 2.6
                readonly property real exitArcSpan: Math.PI * 2 + 1.35
                readonly property real arrivalSpan: 1.0 + (Math.PI * 2) / captureOmega

                // Frame-rate-independent damped 3D parallax cursor & magnetic gravity tether tip
                property real smoothCursorX: 0.0
                property real smoothCursorY: 0.0
                property real smoothTargetX: width * 0.5
                property real smoothTargetY: height * 0.47
                property bool tetherInitialized: false

                // Planet origin (parallax-shifted) and radius shared by the stage and tether layers
                readonly property real planetX: width * 0.5 + smoothCursorX * 1.1
                readonly property real planetY: height * 0.47 + smoothCursorY * 1.1
                readonly property real planetRadius: 45.0 * root.planet.size

                // Orbital-wake tether look. A planet theme may override these; the motion model stays shared.
                //   tetherCurl  - how far the line bows against its ring's orbital direction (0 = straight)
                //   tetherSwing - how hard a selection jump whips the line before it settles
                property real tetherCurl: 0.55
                property real tetherSwing: 1.0
                property color tetherRootColor: root.planet.glow
                property color tetherTipColor: root.accentColor

                // Spring state for the bend (underdamped, so jumps overshoot slightly and settle)
                property real tetherBend: 0.0
                property real tetherBendVel: 0.0
                property real tetherLastX: smoothTargetX
                property real tetherLastY: smoothTargetY

                // Inner ring drifts with increasing angle, outer ring against it
                function orbitSign(globalIdx) {
                    return (globalIdx - pageStart) < 5 ? 1.0 : -1.0;
                }

                // Smooth gravitational lock envelope
                property real lockProgress: hasLock ? 1.0 : 0.0
                Behavior on lockProgress { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                onHasLockChanged: {
                    if (hasLock) {
                        const pos = nodePos(root.selectedAppIndex - pageStart, width, height);
                        if (!tetherInitialized || lockProgress < 0.08) {
                            smoothTargetX = pos.x;
                            smoothTargetY = pos.y;
                            tetherLastX = pos.x;
                            tetherLastY = pos.y;
                            tetherBend = -orbitSign(root.selectedAppIndex) * tetherCurl;
                            tetherBendVel = 0.0;
                            tetherInitialized = true;
                        }
                    }
                }

                FrameAnimation {
                    running: orbitStage.visible
                    onTriggered: {
                        const dt = Math.min(0.05, Math.max(0.001, frameTime));
                        const ck = 1.0 - Math.exp(-dt * 8.5);
                        orbitStage.smoothCursorX += (root.cursorNormX - orbitStage.smoothCursorX) * ck;
                        orbitStage.smoothCursorY += (root.cursorNormY - orbitStage.smoothCursorY) * ck;
                        if (orbitStage.hasLock) {
                            const pos = orbitStage.nodePos(root.selectedAppIndex - orbitStage.pageStart, orbitStage.width, orbitStage.height);
                            const tk = 1.0 - Math.exp(-dt * 18.0);
                            orbitStage.smoothTargetX += (pos.x - orbitStage.smoothTargetX) * tk;
                            orbitStage.smoothTargetY += (pos.y - orbitStage.smoothTargetY) * tk;

                            // Sideways speed of the tether tip, relative to the planet->tip direction
                            const vx = (orbitStage.smoothTargetX - orbitStage.tetherLastX) / dt;
                            const vy = (orbitStage.smoothTargetY - orbitStage.tetherLastY) / dt;
                            const dx = orbitStage.smoothTargetX - orbitStage.planetX;
                            const dy = orbitStage.smoothTargetY - orbitStage.planetY;
                            const len = Math.max(1.0, Math.sqrt(dx * dx + dy * dy));
                            const vPerp = (vx * -dy + vy * dx) / len;
                            const swing = Math.max(-1.3, Math.min(1.3, vPerp / 650.0));

                            // The line lags behind motion: against the orbit at rest, against the jump while moving
                            const goal = -orbitStage.orbitSign(root.selectedAppIndex) * orbitStage.tetherCurl
                                - orbitStage.tetherSwing * swing;
                            orbitStage.tetherBendVel += ((goal - orbitStage.tetherBend) * 150.0 - orbitStage.tetherBendVel * 13.5) * dt;
                            orbitStage.tetherBend += orbitStage.tetherBendVel * dt;
                        }
                        orbitStage.tetherLastX = orbitStage.smoothTargetX;
                        orbitStage.tetherLastY = orbitStage.smoothTargetY;
                    }
                }

                WheelHandler {
                    onWheel: function(event) {
                        if (root.orbitPageCount <= 1 || event.angleDelta.y === 0) return;
                        const delta = event.angleDelta.y < 0 ? 1 : -1;
                        const basePage = root.slingshotRunning ? root.pendingOrbitPage : root.orbitPage;
                        root.selectOrbitPage((basePage + delta + root.orbitPageCount) % root.orbitPageCount);
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.selectedAppIndex = -1
                }

                function slotParams(slotIdx, w, h) {
                    const cx = w * 0.5;
                    const cy = h * 0.47;
                    const inner = slotIdx < 5;
                    const ringCount = inner ? Math.min(5, Math.max(1, pageItems)) : Math.max(1, pageItems - 5);
                    const slot = inner ? slotIdx : (slotIdx - 5);
                    const ringStep = (Math.PI * 2) / ringCount;
                    const dir = inner ? 1.0 : -1.0;
                    const rx = inner ? Math.min(w * 0.25, 168) : Math.min(w * 0.415, 290);
                    const ry = inner ? Math.min(h * 0.305, 122) : Math.min(h * 0.435, 172);
                    const baseAngle = (slot / ringCount) * Math.PI * 2 - Math.PI * 0.5 + (inner ? 0.0 : 0.28);
                    const queueGap = ringStep / captureOmega;
                    const queueOrder = inner ? (ringCount - 1 - slot) : slot;
                    return {
                        cx: cx, cy: cy, inner: inner, ringCount: ringCount, slot: slot,
                        ringStep: ringStep, dir: dir, rx: rx, ry: ry,
                        baseAngle: baseAngle, queueGap: queueGap, queueOrder: queueOrder
                    };
                }

                // Stage 1: accelerate along each ring's natural direction to the bottom tangent,
                // then release tangentially offscreen (inner left, outer right).
                function exitPoint(p, travel, w, h) {
                    const startPhase = p.inner ? root.slingshotStartInnerPhase : root.slingshotStartOuterPhase;
                    const startAngle = p.baseAngle + startPhase;
                    const releaseAngle = Math.PI * 0.5;
                    const angleToRelease = root.positiveAngle(p.dir * (releaseAngle - startAngle));
                    const released = Math.max(0.0, travel - angleToRelease);
                    if (released > 0.0) {
                        return {
                            x: p.cx - p.dir * (p.rx * released + w * 0.42 * released * released),
                            y: p.cy + p.ry + released * released * h * 0.03,
                            released: released
                        };
                    }
                    const sampledAngle = startAngle + p.dir * Math.min(travel, angleToRelease);
                    const bloomMix = Math.min(1.0, root.slingshotStartBloom + Math.min(1.0, travel * 2.5) * (1.0 - root.slingshotStartBloom));
                    const rScale = 0.22 + 0.78 * bloomMix;
                    return {
                        x: p.cx + Math.cos(sampledAngle) * p.rx * rScale,
                        y: p.cy + Math.sin(sampledAngle) * p.ry * rScale,
                        released: 0.0
                    };
                }

                // Stage 2: cubic Bezier approach whose endpoint & tangent at t = 1 match the
                // ellipse bottom tangent exactly, so orbital capture never pauses or kinks.
                function intakePoint(p, distance, w, h) {
                    const releaseAngle = Math.PI * 0.5;
                    if (distance < 1.0) {
                        const t = Math.max(0.0, distance);
                        const p0x = p.cx + p.dir * (w * 0.56);
                        const p0y = h * 0.08;
                        const p1x = p.cx + p.dir * (w * 0.42);
                        const p1y = p.cy + p.ry * 0.12;
                        const p2x = p.cx + p.dir * (p.rx * captureOmega / 3.0);
                        const p2y = p.cy + p.ry;
                        const p3x = p.cx;
                        const p3y = p.cy + p.ry;
                        return {
                            x: root.cubicPoint(p0x, p1x, p2x, p3x, t),
                            y: root.cubicPoint(p0y, p1y, p2y, p3y, t),
                            captured: 0.0
                        };
                    }
                    const captured = distance - 1.0;
                    const sampledAngle = releaseAngle + p.dir * (captured * captureOmega);
                    return {
                        x: p.cx + Math.cos(sampledAngle) * p.rx,
                        y: p.cy + Math.sin(sampledAngle) * p.ry,
                        captured: captured
                    };
                }

                function nodePos(slotIdx, w, h) {
                    const p = slotParams(slotIdx, w, h);
                    if (root.slingshotStage === 1) {
                        const travel = root.slingshotExit * exitArcSpan;
                        const pt = exitPoint(p, travel, w, h);
                        return {
                            x: pt.x,
                            y: pt.y,
                            stagger: 1.0,
                            visible: true,
                            scaleMul: 1.0,
                            rotation: -p.dir * pt.released * 16.0,
                            captureFade: 1.0
                        };
                    }
                    if (root.slingshotStage === 2) {
                        const trainHead = root.slingshotArrival * arrivalSpan;
                        const incomingDistance = Math.max(0.0, trainHead - p.queueOrder * p.queueGap);
                        const pt = intakePoint(p, incomingDistance, w, h);
                        const fadeWindow = Math.min(0.45, Math.max(0.05, p.queueGap * 0.95));
                        const captureFade = Math.max(0.0, 1.0 - pt.captured / fadeWindow);
                        return {
                            x: pt.x,
                            y: pt.y,
                            stagger: 1.0,
                            visible: incomingDistance > 0.001,
                            scaleMul: 0.78 + Math.min(1.0, incomingDistance) * 0.22,
                            rotation: 0.0,
                            captureFade: captureFade
                        };
                    }
                    const ringPhase = p.inner ? root.innerOrbitPhase : root.outerOrbitPhase;
                    // Staggered radial bloom expansion from the planet on initial open
                    const stagger = Math.max(0.0, Math.min(1.0, (root.orbitBloom * 1.38) - (p.inner ? slotIdx * 0.04 : 0.14 + (slotIdx - 5) * 0.035)));
                    const radialScale = 0.22 + 0.78 * stagger;
                    const swirlOffset = (1.0 - stagger) * (p.inner ? -0.45 : 0.32);
                    return {
                        x: p.cx + Math.cos(p.baseAngle + ringPhase + swirlOffset) * p.rx * radialScale,
                        y: p.cy + Math.sin(p.baseAngle + ringPhase + swirlOffset) * p.ry * radialScale,
                        stagger: stagger,
                        visible: stagger > 0.001,
                        scaleMul: 1.0,
                        rotation: 0.0,
                        captureFade: 0.0
                    };
                }

                function trailPos(slotIdx, trailIdx, w, h) {
                    const p = slotParams(slotIdx, w, h);
                    if (root.slingshotStage === 1) {
                        const travel = root.slingshotExit * exitArcSpan;
                        const lag = (trailIdx + 1) * 0.068;
                        const pt = exitPoint(p, Math.max(0.0, travel - lag), w, h);
                        return { x: pt.x, y: pt.y, lag: lag, travelled: travel };
                    }
                    if (root.slingshotStage === 2) {
                        const trainHead = root.slingshotArrival * arrivalSpan;
                        const incomingDistance = Math.max(0.0, trainHead - p.queueOrder * p.queueGap);
                        const lag = (trailIdx + 1) * 0.042;
                        const pt = intakePoint(p, Math.max(0.0, incomingDistance - lag), w, h);
                        return { x: pt.x, y: pt.y, lag: lag, travelled: incomingDistance };
                    }
                    return { x: 0, y: 0, lag: 0.01, travelled: 0 };
                }

                // RAY-SHADED PLANET: ONE SHADER DRAWS WHICHEVER OF THE EIGHT IS CHOSEN
                ShaderEffect {
                    id: planetShader
                    anchors.fill: parent
                    property real uPlanet: root.planetIndex
                    property real uTime: root.orbitPhase
                    property real uLock: orbitStage.lockProgress
                    property real uTyping: root.typingEnergy
                    property vector2d uResolution: Qt.vector2d(width, height)
                    property vector2d uCursor: Qt.vector2d(orbitStage.smoothCursorX, orbitStage.smoothCursorY)
                    property color uAccent: root.accentColor
                    property color uText: Kirigami.Theme.textColor
                    fragmentShader: Qt.resolvedUrl("../shaders/planet_stage.frag.qsb")
                }

                // Orbital-wake tether to the selected app. Planet-agnostic: any stage shader can sit beneath it.
                ShaderEffect {
                    id: tetherShader
                    anchors.fill: parent
                    visible: orbitStage.hasLock && orbitStage.lockProgress > 0.01
                    property real uTime: root.orbitPhase
                    property real uLock: orbitStage.lockProgress
                    property real uBend: orbitStage.tetherBend
                    property real uRadius: orbitStage.planetRadius
                    property real uTipGap: 27.0
                    property vector2d uResolution: Qt.vector2d(width, height)
                    property vector2d uOrigin: Qt.vector2d(orbitStage.planetX, orbitStage.planetY)
                    property vector2d uTarget: Qt.vector2d(orbitStage.smoothTargetX, orbitStage.smoothTargetY)
                    property color uRootColor: orbitStage.tetherRootColor
                    property color uTipColor: orbitStage.tetherTipColor
                    fragmentShader: Qt.resolvedUrl("../shaders/orbit_tether.frag.qsb")
                }

                // Center Holographic Core (shows selected app cleanly on hover/focus)
                Item {
                    id: coreOverlay
                    z: 20
                    width: 88
                    height: 88
                    x: orbitStage.width * 0.5 + orbitStage.smoothCursorX * 1.1 - width * 0.5
                    y: orbitStage.height * 0.47 + orbitStage.smoothCursorY * 1.1 - height * 0.5
                    readonly property var activeItem: (!root.slingshotRunning && root.filteredRevision >= 0 && root.selectedAppIndex >= 0 && root.selectedAppIndex < filteredApps.count)
                        ? filteredApps.get(root.selectedAppIndex)
                        : null

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 44
                        height: 44
                        source: coreOverlay.activeItem ? coreOverlay.activeItem.icon : ""
                        visible: opacity > 0.01
                        opacity: coreOverlay.activeItem !== null ? 1.0 : 0.0
                        scale: coreOverlay.activeItem !== null ? (coreMouse.pressed ? 0.92 : 1.0) : 0.78
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on scale { SpringAnimation { spring: 5.5; damping: 0.38 } }
                    }

                    MouseArea {
                        id: coreMouse
                        anchors.fill: parent
                        cursorShape: coreOverlay.activeItem ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: if (coreOverlay.activeItem) root.launchAt(root.selectedAppIndex)
                    }
                }

                // Collision-free matte obsidian capsule badge directly beneath the planet on hover/selection
                Rectangle {
                    id: activeBadge
                    z: 30
                    property string cachedName: ""
                    onOpacityChanged: if (opacity <= 0.01) cachedName = ""
                    Connections {
                        target: coreOverlay
                        function onActiveItemChanged() {
                            if (coreOverlay.activeItem) activeBadge.cachedName = coreOverlay.activeItem.name;
                        }
                    }
                    visible: opacity > 0.01 && cachedName.length > 0
                    opacity: coreOverlay.activeItem !== null ? 1.0 : 0.0
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: orbitStage.height * 0.47 + Math.max(47, orbitStage.planetRadius + 2) + (coreOverlay.activeItem !== null ? 0 : 6)
                    width: Math.min(236, badgeText.implicitWidth + 24)
                    height: 26
                    radius: 9
                    color: Qt.rgba(0.067, 0.067, 0.086, 0.93)
                    border.width: 1
                    border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.40)
                    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    Behavior on y { SpringAnimation { spring: 6.0; damping: 0.44; epsilon: 0.2 } }
                    Behavior on width { SpringAnimation { spring: 6.5; damping: 0.48; epsilon: 0.2 } }

                    Text {
                        id: badgeText
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - 20)
                        horizontalAlignment: Text.AlignHCenter
                        text: activeBadge.cachedName
                        color: Kirigami.Theme.textColor
                        font.family: root.monoFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                }

                // Orbiting App Nodes (counter-rotating medallions with Parallax-style slingshot & orbital capture trails)
                Repeater {
                    model: orbitStage.pageItems
                    Item {
                        id: orbNode
                        required property int index
                        readonly property int globalIdx: orbitStage.pageStart + index
                        readonly property var entry: (root.filteredRevision >= 0 && globalIdx < filteredApps.count)
                            ? filteredApps.get(globalIdx)
                            : null
                        readonly property var pos: orbitStage.nodePos(index, orbitStage.width, orbitStage.height)
                        readonly property bool selected: !root.slingshotRunning && (globalIdx === root.selectedAppIndex || orbMouse.containsMouse)
                        readonly property real nodeScale: (0.45 + 0.55 * pos.stagger) * pos.scaleMul * (orbMouse.pressed && !root.slingshotRunning ? 0.92 : (selected ? 1.18 : 1.0))
                        z: selected ? 18 : 6
                        width: 46
                        height: 46
                        x: pos.x - 23
                        y: pos.y - 23
                        visible: pos.visible

                        // Trailing motion afterimages active only during slingshot exit & orbital capture
                        Loader {
                            anchors.fill: parent
                            active: root.slingshotRunning && root.motionEnabled
                            z: -1
                            sourceComponent: Component {
                                Item {
                                    anchors.fill: parent
                                    Repeater {
                                        model: 3
                                        Rectangle {
                                            id: trailGhost
                                            required property int index
                                            readonly property var sample: orbitStage.trailPos(orbNode.index, index, orbitStage.width, orbitStage.height)
                                            width: 46
                                            height: 46
                                            radius: 23
                                            x: sample.x - orbNode.pos.x
                                            y: sample.y - orbNode.pos.y
                                            visible: root.slingshotStage !== 0
                                                && sample.travelled > sample.lag * 0.35
                                                && orbNode.pos.captureFade > 0.001
                                            opacity: Math.max(0.0, 0.36 - index * 0.095)
                                                * Math.min(1.0, sample.travelled / Math.max(0.001, sample.lag))
                                                * orbNode.pos.captureFade
                                            scale: orbNode.nodeScale * (0.94 - index * 0.075)
                                            color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22)
                                            border.width: 1
                                            border.color: Qt.rgba(orbitStage.tetherRootColor.r, orbitStage.tetherRootColor.g, orbitStage.tetherRootColor.b, 0.36)

                                            Kirigami.Icon {
                                                anchors.centerIn: parent
                                                width: 24
                                                height: 24
                                                opacity: 0.65
                                                source: orbNode.entry ? orbNode.entry.icon : "application-x-executable"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: orbBody
                            anchors.fill: parent
                            radius: 23
                            rotation: orbNode.pos.rotation
                            scale: orbNode.nodeScale
                            opacity: root.slingshotRunning ? 1.0 : (orbNode.pos.stagger * ((orbitStage.hasLock && !orbNode.selected) ? 0.54 : 1.0))
                            color: orbNode.selected
                                ? Kirigami.Theme.alternateBackgroundColor
                                : Qt.rgba(Kirigami.Theme.backgroundColor.r, Kirigami.Theme.backgroundColor.g, Kirigami.Theme.backgroundColor.b, 0.92)
                            border.width: orbNode.selected ? 1.8 : 1
                            border.color: orbNode.selected
                                ? root.accentColor
                                : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.12)
                            Behavior on scale { enabled: !root.slingshotRunning; SpringAnimation { spring: 5.8; damping: 0.36; epsilon: 0.004 } }
                            Behavior on opacity { enabled: !root.slingshotRunning; NumberAnimation { duration: 150 } }
                            Behavior on color { ColorAnimation { duration: 130 } }
                            Behavior on border.color { ColorAnimation { duration: 130 } }

                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 26
                                height: 26
                                source: orbNode.entry ? orbNode.entry.icon : "application-x-executable"
                            }
                        }

                        MouseArea {
                            id: orbMouse
                            anchors.fill: parent
                            enabled: !root.slingshotRunning
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onEntered: root.selectedAppIndex = orbNode.globalIdx
                            onClicked: root.launchAt(orbNode.globalIdx)
                        }
                    }
                }

                // Subtle orbital pagination bar with quiet chevrons when category has > 12 apps
                Row {
                    visible: root.orbitPageCount > 1
                    z: 25
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottomMargin: 2
                    spacing: 8

                    Text {
                        text: "‹"
                        anchors.verticalCenter: parent.verticalCenter
                        color: pgPrevMouse.containsMouse ? root.accentColor : Kirigami.Theme.disabledTextColor
                        opacity: pgPrevMouse.containsMouse ? 1.0 : 0.55
                        font.family: root.monoFamily
                        font.pixelSize: 13
                        font.bold: true
                        MouseArea {
                            id: pgPrevMouse
                            anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const basePage = root.slingshotRunning ? root.pendingOrbitPage : root.orbitPage;
                                root.selectOrbitPage((basePage - 1 + root.orbitPageCount) % root.orbitPageCount);
                            }
                        }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Repeater {
                            id: pgDots
                            // Eight dots at most; the window slides so the current page always has one.
                            readonly property int first: Math.max(0, Math.min(root.orbitPageCount - 8, root.orbitPage - 3))
                            model: Math.min(8, root.orbitPageCount)
                            Rectangle {
                                id: pgDot
                                required property int index
                                readonly property int page: pgDots.first + index
                                readonly property bool active: page === root.orbitPage
                                width: active ? 18 : 5
                                height: 5
                                radius: 2.5
                                color: active ? root.accentColor : Kirigami.Theme.disabledTextColor
                                opacity: active ? 1.0 : (pgDotMouse.containsMouse ? 0.72 : 0.35)
                                Behavior on width { SpringAnimation { spring: 5.5; damping: 0.42 } }
                                MouseArea {
                                    id: pgDotMouse
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectOrbitPage(pgDot.page)
                                }
                            }
                        }
                    }

                    Text {
                        text: "›"
                        anchors.verticalCenter: parent.verticalCenter
                        color: pgNextMouse.containsMouse ? root.accentColor : Kirigami.Theme.disabledTextColor
                        opacity: pgNextMouse.containsMouse ? 1.0 : 0.55
                        font.family: root.monoFamily
                        font.pixelSize: 13
                        font.bold: true
                        MouseArea {
                            id: pgNextMouse
                            anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const basePage = root.slingshotRunning ? root.pendingOrbitPage : root.orbitPage;
                                root.selectOrbitPage((basePage + 1) % root.orbitPageCount);
                            }
                        }
                    }
                }
            }

            // ------------------------------------------------------------
            // AIRY BORDERLESS 4-COLUMN GRID (GRID MODE)
            // ------------------------------------------------------------
            GridView {
                id: appGrid
                visible: root.searchText.trim().length === 0 && !root.orbitalMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                cellWidth: Math.floor(width / 4)
                cellHeight: 94
                model: filteredApps
                currentIndex: root.selectedAppIndex

                delegate: Item {
                    id: cardWrap
                    required property int index
                    required property string name
                    required property string icon
                    width: appGrid.cellWidth
                    height: appGrid.cellHeight
                    readonly property bool highlighted: index === root.selectedAppIndex || cardMouse.containsMouse

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 4
                        radius: 12
                        color: cardWrap.highlighted
                            ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.068)
                            : "transparent"
                        border.width: 1
                        border.color: cardWrap.highlighted
                            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.32)
                            : "transparent"
                        scale: cardMouse.pressed ? 0.96 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on border.color { ColorAnimation { duration: 110 } }
                        Behavior on scale { SpringAnimation { spring: 6.0; damping: 0.42 } }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            Kirigami.Icon {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                source: cardWrap.icon
                                scale: cardWrap.highlighted ? 1.10 : 1.0
                                Behavior on scale { SpringAnimation { spring: 5.5; damping: 0.36 } }
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: cardWrap.name
                                color: cardWrap.highlighted ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
                                font.family: root.monoFamily
                                font.pixelSize: 11
                                font.weight: cardWrap.highlighted ? Font.Bold : Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selectedAppIndex = cardWrap.index
                            onClicked: root.launchAt(cardWrap.index)
                        }
                    }
                }
            }

            // ------------------------------------------------------------
            // CLEAN BORDERLESS SEARCH LIST + CALCULATOR / EMPTY STAGE
            // ------------------------------------------------------------
            Item {
                visible: root.searchText.trim().length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true

                ListView {
                    id: searchList
                    anchors.fill: parent
                    visible: filteredApps.count > 0
                    clip: true
                    spacing: 4
                    model: filteredApps
                    currentIndex: root.selectedAppIndex

                    delegate: Rectangle {
                        id: resRow
                        required property int index
                        required property string name
                        required property string icon
                        required property string desc
                        readonly property bool active: index === root.selectedAppIndex || resMouse.containsMouse
                        width: searchList.width
                        height: 48
                        radius: 10
                        color: active
                            ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.072)
                            : "transparent"
                        Behavior on color { ColorAnimation { duration: 100 } }

                        // Serpantinum crisp vertical accent bar on active row
                        Rectangle {
                            visible: resRow.active
                            anchors.left: parent.left
                            anchors.leftMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: 22
                            radius: 1.5
                            color: root.accentColor
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 34
                                Layout.preferredHeight: 34
                                radius: 9
                                color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.045)
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 24
                                    height: 24
                                    source: resRow.icon
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: resRow.name
                                    color: Kirigami.Theme.textColor
                                    font.family: root.monoFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: resRow.desc.length > 0
                                    Layout.fillWidth: true
                                    text: resRow.desc
                                    color: Kirigami.Theme.disabledTextColor
                                    font.family: root.monoFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        MouseArea {
                            id: resMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selectedAppIndex = resRow.index
                            onClicked: root.launchAt(resRow.index)
                        }
                    }
                }

                // Clean Calculator Result Stage when typing arithmetic with no matching apps
                Column {
                    visible: filteredApps.count === 0 && root.mathResult.length > 0
                    anchors.centerIn: parent
                    spacing: 10

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.searchText.trim()
                        color: Kirigami.Theme.disabledTextColor
                        font.family: root.monoFamily
                        font.pixelSize: 13
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "= " + root.mathResult
                        color: root.accentColor
                        font.family: root.monoFamily
                        font.pixelSize: 42
                        font.weight: Font.Bold
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: copyStageLbl.implicitWidth + 24
                        height: 28
                        radius: 8
                        color: root.mathCopied
                            ? root.accentColor
                            : (copyStageMouse.containsMouse
                                ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.09)
                                : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.05))
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Text {
                            id: copyStageLbl
                            anchors.centerIn: parent
                            text: root.mathCopied ? "Copied" : "Copy result"
                            color: root.mathCopied ? root.accentFg : Kirigami.Theme.textColor
                            font.family: root.monoFamily
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: copyStageMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.copyMathResult()
                        }
                    }
                }

                // Restrained empty state when no apps match
                Text {
                    visible: filteredApps.count === 0 && root.mathResult.length === 0
                    anchors.centerIn: parent
                    text: "No matching applications"
                    color: Kirigami.Theme.disabledTextColor
                    font.family: root.monoFamily
                    font.pixelSize: 12
                }
            }

            // ------------------------------------------------------------
            // WHISPER-THIN FOOTER BAR: TIME + MOON · QUICK ICONS · SESSION ICONS
            // ------------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.06)
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                spacing: 8

                // Left: clean moon disc + time + date (zero boxes)
                Row {
                    spacing: 8
                    Canvas {
                        id: footerMoon
                        width: 14; height: 14
                        anchors.verticalCenter: parent.verticalCenter
                        antialiasing: true
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            const cx = 7, cy = 7, r = 5.4;
                            ctx.fillStyle = "rgba(140,142,158,0.22)";
                            ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.fill();
                            const phase = root.lunarCycle;
                            const waxing = phase < 0.5;
                            const k = Math.cos(phase * 2.0 * Math.PI);
                            ctx.save();
                            ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.clip();
                            ctx.fillStyle = "#eee9dc";
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, waxing ? -Math.PI * 0.5 : Math.PI * 0.5, waxing ? Math.PI * 0.5 : Math.PI * 1.5);
                            ctx.closePath(); ctx.fill();
                            ctx.fillStyle = (k >= 0) ? "#16161d" : "#eee9dc";
                            ctx.beginPath();
                            ctx.ellipse(cx - Math.abs(k) * r, cy - r, Math.abs(k) * r * 2, r * 2);
                            ctx.fill();
                            ctx.restore();
                            ctx.strokeStyle = "rgba(238,233,220,0.22)";
                            ctx.lineWidth = 0.8;
                            ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.stroke();
                        }
                    }
                    Text {
                        text: Qt.formatTime(root.now, "HH:mm")
                        color: Kirigami.Theme.textColor
                        font.family: root.monoFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: Qt.formatDate(root.now, "ddd dd MMM")
                        color: Kirigami.Theme.disabledTextColor
                        font.family: root.monoFamily
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Item { Layout.fillWidth: true }

                // Center: 4 clean icon-only quick actions
                Row {
                    spacing: 4
                    Repeater {
                        model: root.quickActions
                        Rectangle {
                            id: qBtn
                            required property int index
                            required property var modelData
                            width: 28; height: 28; radius: 8
                            color: qMouse.containsMouse
                                ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.08)
                                : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 16; height: 16
                                source: qBtn.modelData.icon
                                scale: qMouse.pressed ? 0.90 : (qMouse.containsMouse ? 1.10 : 1.0)
                                Behavior on scale { SpringAnimation { spring: 5.5; damping: 0.36 } }
                            }
                            QQC2.ToolTip.visible: qMouse.containsMouse
                            QQC2.ToolTip.delay: 450
                            QQC2.ToolTip.text: qBtn.modelData.tip
                            MouseArea {
                                id: qMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.runQuickAction(qBtn.index)
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Right: session actions
                Row {
                    spacing: 4
                    Repeater {
                        model: [
                            { id: "lock", icon: "system-lock-screen", danger: false, tip: "Lock" },
                            { id: "logout", icon: "system-log-out", danger: false, tip: "Log Out" },
                            { id: "sleep", icon: "system-suspend", danger: false, tip: "Sleep" },
                            { id: "reboot", icon: "system-reboot", danger: false, tip: "Reboot" },
                            { id: "power", icon: "system-shutdown", danger: true, tip: "Shut Down" }
                        ]
                        Rectangle {
                            id: sBtn
                            required property var modelData
                            visible: modelData.id !== "logout" || sessions.canLogout
                            width: 28; height: 28; radius: 8
                            color: sMouse.containsMouse
                                ? (modelData.danger ? Kirigami.Theme.negativeTextColor : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.085))
                                : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 15; height: 15
                                source: sBtn.modelData.icon
                                isMask: true
                                color: sMouse.containsMouse
                                    ? (sBtn.modelData.danger ? "#101016" : Kirigami.Theme.textColor)
                                    : Kirigami.Theme.disabledTextColor
                                scale: sMouse.pressed ? 0.90 : (sMouse.containsMouse ? 1.10 : 1.0)
                                Behavior on scale { SpringAnimation { spring: 5.5; damping: 0.36 } }
                            }
                            QQC2.ToolTip.visible: sMouse.containsMouse
                            QQC2.ToolTip.delay: 450
                            QQC2.ToolTip.text: sBtn.modelData.tip
                            MouseArea {
                                id: sMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.expanded = false;
                                    if (sBtn.modelData.id === "lock") sessions.lock();
                                    else if (sBtn.modelData.id === "logout") sessions.requestLogout();
                                    else if (sBtn.modelData.id === "sleep") sessions.suspend();
                                    else if (sBtn.modelData.id === "reboot") sessions.requestReboot();
                                    else if (sBtn.modelData.id === "power") sessions.requestShutdown();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
