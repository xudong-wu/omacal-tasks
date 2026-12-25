import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
    id: root
    moduleName: "xudong.omacal-tasks"
    ipcTarget: "xudong.omacal-tasks"
    manageIpc: false

    readonly property string pluginVersion: "1.0.0"

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    // User-tunable settings from ~/.config/omarchy/shell.json.
    readonly property bool showCount: root.setting("showCount", true) === true
    readonly property bool initialShowDone: root.setting("showDone", false) === true
    readonly property string defaultListName: typeof root.setting("defaultList", "") === "string"
        ? root.setting("defaultList", "") : ""
    readonly property int refreshMs: Model.refreshIntervalMs(root.setting("refreshMinutes", 0))

    // Live data state (also inspectable/settable via `omarchy agent look plugin --set`).
    property var tasks: []
    property var lists: []
    property bool available: true
    property bool loaded: false
    property string readError: ""
    property string listsError: ""
    property string tasksError: ""
    property string writeError: ""
    property bool busy: false
    property bool refreshing: listsProc.running || tasksProc.running
    property int selectedListId: 0
    property bool appliedDefaultList: false
    property double nowMs: Date.now()

    readonly property var summary: Model.summarize(tasks, selectedListId, nowMs)
    readonly property string stateKey: Model.stateKey(available, readError, lists.length > 0, summary)
    readonly property bool hasUrgent: !available || summary.overdue > 0
    readonly property bool showingPill: !button.vertical && available && summary.overdue > 0
    readonly property color signalColor: hasUrgent
        ? Commons.Color.urgent
        : root.barForeground

    readonly property string stateDir: {
        var xdg = Quickshell.env("XDG_STATE_HOME")
        if (xdg && xdg.length > 0 && xdg.charAt(0) === "/")
            return xdg
        var home = Quickshell.env("HOME")
        return home && home.length > 0 && home.charAt(0) === "/" ? home + "/.local/state" : ""
    }
    readonly property string upcomingPath: stateDir ? stateDir + "/omacal/upcoming.json" : ""

    Commons.Translations {
        id: tr
        directory: Qt.resolvedUrl("i18n")
    }

    Commons.ShellIpc {
        target: root.ipcTarget
        function show(): void { root.open() }
        function hide(): void { root.close() }
        function open(): void { root.open() }
        function close(): void { root.close() }
        function toggle(): void { root.toggle() }
        function add(): void {
            if (!root.opened)
                root.open()
            Qt.callLater(function() { view.openAdd() })
        }
        function refresh(): void { root.refreshAll() }
        function status(): string {
            return JSON.stringify({
                version: root.pluginVersion,
                opened: root.opened,
                available: root.available,
                state: root.stateKey,
                open: root.summary.open,
                overdue: root.summary.overdue,
                dueToday: root.summary.dueToday,
                done: root.summary.done,
                lists: root.lists.length,
                readError: root.readError,
                writeError: root.writeError
            })
        }
    }

    function tooltipDetail() {
        if (!available)
            return tr.t("status." + Model.readErrorKey(readError))
        if (lists.length === 0)
            return tr.t("status.noLists")
        if (summary.open === 0)
            return tr.t("status.clear")
        return tr.tn("count.open", summary.open).arg(Commons.I18n.formatNumber(summary.open, 0))
    }

    function tooltipExtra() {
        if (!available || lists.length === 0)
            return ""
        if (summary.overdue > 0)
            return tr.tn("count.overdue", summary.overdue).arg(Commons.I18n.formatNumber(summary.overdue, 0))
        if (summary.dueToday > 0)
            return tr.tn("count.today", summary.dueToday).arg(Commons.I18n.formatNumber(summary.dueToday, 0))
        return ""
    }

    function syncAvailability() {
        if (tasksError.length > 0) {
            available = false
            readError = tasksError
        } else if (listsError.length > 0 && lists.length === 0) {
            available = false
            readError = listsError
        } else {
            available = true
            readError = ""
        }
    }

    function scheduleMidnightTick() {
        midnightTimer.interval = Model.msUntilNextMidnight(nowMs)
        midnightTimer.restart()
    }

    function refreshAll() {
        nowMs = Date.now()
        scheduleMidnightTick()
        listsProc.begin()
        tasksProc.begin()
    }

    function runMutation(op, params) {
        if (actionProc.running || busy)
            return
        if (op === "add" && params && typeof params.title === "string") {
            var trimmed = Model.cleanSingleLine(params.title, Model.MAX_TITLE_LENGTH)
            if (trimmed.indexOf("--") === 0) {
                writeError = "invalidInput"
                return
            }
        }
        var argv = Model.args(op, params)
        if (!argv.length)
            return
        writeError = ""
        busy = true
        actionProc.pendingOp = op
        actionProc.command = ["omacal"].concat(argv)
        actionProc.begin()
    }

    function handleListsResult(code, raw) {
        var parsed = Model.parseLists(raw)
        if (code === 0 && parsed.ok) {
            listsError = ""
            lists = parsed.lists
            if (!appliedDefaultList && defaultListName.length > 0) {
                var match = Model.findListByName(lists, defaultListName)
                if (match > 0)
                    selectedListId = match
                appliedDefaultList = true
            } else if (selectedListId > 0) {
                var stillExists = false
                for (var i = 0; i < lists.length; i++) {
                    if (lists[i].id === selectedListId) {
                        stillExists = true
                        break
                    }
                }
                if (!stillExists)
                    selectedListId = 0
            }
        } else {
            listsError = Model.readErrorKey(Model.errorKey(code, parsed))
            if (listsError === "notInstalled" || listsError === "noDatabase")
                lists = []
        }
        syncAvailability()
    }

    function handleTasksResult(code, raw) {
        loaded = true
        var parsed = Model.parseTasks(raw)
        if (code === 0 && parsed.ok) {
            tasksError = ""
            tasks = parsed.tasks
        } else {
            tasksError = Model.readErrorKey(Model.errorKey(code, parsed))
            tasks = []
        }
        syncAvailability()
    }

    function handleActionResult(code, raw, op) {
        busy = false
        var parsed = Model.parseEnvelope(raw)
        if (code === 0 && parsed.ok) {
            writeError = ""
            if (op === "add")
                view.finishAdd()
            refreshAll()
        } else {
            writeError = Model.writeErrorKey(Model.errorKey(code, parsed))
        }
    }

    onInitialShowDoneChanged: view.showDone = initialShowDone
    onDefaultListNameChanged: {
        appliedDefaultList = false
        if (lists.length > 0) {
            selectedListId = defaultListName.length > 0 ? Model.findListByName(lists, defaultListName) : 0
            appliedDefaultList = true
        }
    }

    Component.onCompleted: {
        view.showDone = initialShowDone
        refreshAll()
    }

    onOpenedChanged: {
        if (opened) {
            writeError = ""
            view.resetNavigation()
            refreshAll()
            Qt.callLater(function() {
                if (!view.inputActive)
                    keys.forceActiveFocus()
            })
        } else {
            view.closeAdd()
        }
    }

    // Event-driven refresh when OmaCal updates its local state file (no idle polling).
    FileView {
        id: stateWatcher
        path: root.upcomingPath
        watchChanges: root.upcomingPath.length > 0
        printErrors: false
        preload: false
        onFileChanged: watchDebounce.restart()
    }

    Timer {
        id: watchDebounce
        interval: 450
        repeat: false
        onTriggered: root.refreshAll()
    }

    // Fires once per local midnight so overdue badges stay accurate overnight without polling.
    Timer {
        id: midnightTimer
        repeat: false
        onTriggered: {
            root.nowMs = Date.now()
            root.scheduleMidnightTick()
        }
    }

    // Optional user-configured background polling (disabled by default: refreshMinutes = 0).
    Timer {
        id: pollTimer
        interval: root.refreshMs > 0 ? root.refreshMs : 60000
        running: root.refreshMs > 0
        repeat: true
        onTriggered: root.refreshAll()
    }

    Process {
        id: listsProc
        property bool activeRun: false
        property bool startedRun: false
        property bool exited: false
        property bool outDone: false
        property bool finished: false
        property bool rerunQueued: false
        property int exitCode: 0
        property string outText: ""
        function begin() {
            if (running || activeRun) {
                rerunQueued = true
                return
            }
            activeRun = true
            startedRun = false
            exited = false
            outDone = false
            finished = false
            rerunQueued = false
            exitCode = 0
            outText = ""
            command = ["omacal"].concat(Model.args("lists"))
            listsTimeout.restart()
            running = true
        }
        function maybeFinish() {
            if (finished || !exited || !outDone)
                return
            finished = true
            activeRun = false
            listsFallback.stop()
            listsTimeout.stop()
            root.handleListsResult(exitCode, outText)
            if (rerunQueued) {
                rerunQueued = false
                Qt.callLater(begin)
            }
        }
        stdout: StdioCollector {
            id: listsStdout
            waitForEnd: true
            onStreamFinished: {
                listsProc.outText = text
                listsProc.outDone = true
                listsProc.maybeFinish()
            }
        }
        onStarted: startedRun = true
        onExited: function(code, status) {
            exited = true
            exitCode = code
            if (outDone)
                maybeFinish()
            else
                listsFallback.restart()
        }
        onRunningChanged: {
            // Quickshell flips running=false without onExited when a binary is missing (ENOENT).
            if (!running && activeRun && !exited && !finished) {
                exited = true
                outDone = true
                exitCode = startedRun ? 1 : 127
                outText = listsStdout.text || ""
                maybeFinish()
            }
        }
    }

    Timer {
        id: listsFallback
        interval: 250
        repeat: false
        onTriggered: {
            if (listsProc.exited && !listsProc.outDone && !listsProc.finished) {
                listsProc.outText = listsStdout.text || ""
                listsProc.outDone = true
                listsProc.maybeFinish()
            }
        }
    }

    Timer {
        id: listsTimeout
        interval: 15000
        repeat: false
        onTriggered: {
            if (listsProc.activeRun && !listsProc.finished) {
                listsProc.exited = true
                listsProc.outDone = true
                listsProc.exitCode = 124
                listsProc.outText = ""
                listsProc.running = false
                listsProc.maybeFinish()
            }
        }
    }

    Process {
        id: tasksProc
        property bool activeRun: false
        property bool startedRun: false
        property bool exited: false
        property bool outDone: false
        property bool finished: false
        property bool rerunQueued: false
        property int exitCode: 0
        property string outText: ""
        function begin() {
            if (running || activeRun) {
                rerunQueued = true
                return
            }
            activeRun = true
            startedRun = false
            exited = false
            outDone = false
            finished = false
            rerunQueued = false
            exitCode = 0
            outText = ""
            command = ["omacal"].concat(Model.args("tasks"))
            tasksTimeout.restart()
            running = true
        }
        function maybeFinish() {
            if (finished || !exited || !outDone)
                return
            finished = true
            activeRun = false
            tasksFallback.stop()
            tasksTimeout.stop()
            root.handleTasksResult(exitCode, outText)
            if (rerunQueued) {
                rerunQueued = false
                Qt.callLater(begin)
            }
        }
        stdout: StdioCollector {
            id: tasksStdout
            waitForEnd: true
            onStreamFinished: {
                tasksProc.outText = text
                tasksProc.outDone = true
                tasksProc.maybeFinish()
            }
        }
        onStarted: startedRun = true
        onExited: function(code, status) {
            exited = true
            exitCode = code
            if (outDone)
                maybeFinish()
            else
                tasksFallback.restart()
        }
        onRunningChanged: {
            if (!running && activeRun && !exited && !finished) {
                exited = true
                outDone = true
                exitCode = startedRun ? 1 : 127
                outText = tasksStdout.text || ""
                maybeFinish()
            }
        }
    }

    Timer {
        id: tasksFallback
        interval: 250
        repeat: false
        onTriggered: {
            if (tasksProc.exited && !tasksProc.outDone && !tasksProc.finished) {
                tasksProc.outText = tasksStdout.text || ""
                tasksProc.outDone = true
                tasksProc.maybeFinish()
            }
        }
    }

    Timer {
        id: tasksTimeout
        interval: 15000
        repeat: false
        onTriggered: {
            if (tasksProc.activeRun && !tasksProc.finished) {
                tasksProc.exited = true
                tasksProc.outDone = true
                tasksProc.exitCode = 124
                tasksProc.outText = ""
                tasksProc.running = false
                tasksProc.maybeFinish()
            }
        }
    }

    Process {
        id: actionProc
        property string pendingOp: ""
        property bool activeRun: false
        property bool startedRun: false
        property bool exited: false
        property bool outDone: false
        property bool finished: false
        property int exitCode: 0
        property string outText: ""
        function begin() {
            activeRun = true
            startedRun = false
            exited = false
            outDone = false
            finished = false
            exitCode = 0
            outText = ""
            actionTimeout.restart()
            running = true
        }
        function maybeFinish() {
            if (finished || !exited || !outDone)
                return
            finished = true
            activeRun = false
            actionFallback.stop()
            actionTimeout.stop()
            root.handleActionResult(exitCode, outText, pendingOp)
        }
        stdout: StdioCollector {
            id: actionStdout
            waitForEnd: true
            onStreamFinished: {
                actionProc.outText = text
                actionProc.outDone = true
                actionProc.maybeFinish()
            }
        }
        onStarted: startedRun = true
        onExited: function(code, status) {
            exited = true
            exitCode = code
            if (outDone)
                maybeFinish()
            else
                actionFallback.restart()
        }
        onRunningChanged: {
            if (!running && activeRun && !exited && !finished) {
                exited = true
                outDone = true
                exitCode = startedRun ? 1 : 127
                outText = actionStdout.text || ""
                maybeFinish()
            }
        }
    }

    Timer {
        id: actionFallback
        interval: 250
        repeat: false
        onTriggered: {
            if (actionProc.exited && !actionProc.outDone && !actionProc.finished) {
                actionProc.outText = actionStdout.text || ""
                actionProc.outDone = true
                actionProc.maybeFinish()
            }
        }
    }

    Timer {
        id: actionTimeout
        interval: 15000
        repeat: false
        onTriggered: {
            if (actionProc.activeRun && !actionProc.finished) {
                actionProc.exited = true
                actionProc.outDone = true
                actionProc.exitCode = 124
                actionProc.outText = ""
                actionProc.running = false
                actionProc.maybeFinish()
            }
        }
    }

    Rectangle {
        visible: root.showingPill
        anchors.centerIn: parent
        width: parent.width - Style.space(2)
        height: Math.min(parent.height, Style.space(21))
        radius: Style.space(6)
        color: Util.mix(Commons.Color.popups.background, Commons.Color.urgent, 0.14)
    }

    BarIconButton {
        id: button
        bar: root.bar
        anchors.fill: parent
        text: Model.barGlyph(root.stateKey)
        labelText: !button.vertical && root.showCount && root.available && root.summary.open > 0
            ? Commons.I18n.formatNumber(root.summary.open, 0) : ""
        foreground: root.signalColor
        dimmed: root.available && root.summary.open === 0
        tooltipText: Model.tooltip(tr.t("name"), root.tooltipDetail(), root.tooltipExtra())
        onPressed: function(mouseButton) {
            if (mouseButton === Qt.RightButton) {
                if (!root.opened)
                    root.open()
                Qt.callLater(function() { view.openAdd() })
            } else {
                root.toggle()
            }
        }
    }

    KeyboardPanel {
        id: panel
        anchorItem: button
        owner: root
        bar: root.bar
        open: root.opened
        focusTarget: keys
        contentWidth: panel.fittedContentWidth(Style.space(410))
        contentHeight: panel.fittedContentHeight(view.implicitHeight)

        PanelKeyCatcher {
            id: keys
            anchors.fill: parent
            blocked: view.inputActive
            onCloseRequested: {
                if (!view.goBack())
                    root.close()
            }
            onTabRequested: function(direction) { root.switchPanel(direction) }
            onMoveRequested: function(dx, dy) { view.moveCursor(dx, dy) }
            onActivateRequested: view.activateCursor()
            onTextKey: function(text) { view.shortcut(text) }

            Flickable {
                id: scroller
                anchors.fill: parent
                clip: true
                interactive: contentHeight > height + 1
                contentWidth: width
                contentHeight: view.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                TasksCard {
                    id: view
                    width: scroller.width
                    tasks: root.tasks
                    lists: root.lists
                    available: root.available
                    readError: root.readError
                    writeError: root.writeError
                    busy: root.busy
                    refreshing: root.refreshing
                    selectedListId: root.selectedListId
                    panelVisible: root.opened
                    nowMs: root.nowMs

                    onSelectListRequested: function(listId) {
                        root.selectedListId = listId
                        scroller.contentY = 0
                    }
                    onRefreshRequested: root.refreshAll()
                    onDismissWriteError: root.writeError = ""
                    onOpenAppRequested: {
                        root.close()
                        Quickshell.execDetached(["omacal"])
                    }
                    onAddTaskRequested: function(title, listId, due, priority) {
                        root.runMutation("add", {
                            title: title,
                            listId: listId,
                            due: due,
                            priority: priority
                        })
                    }
                    onToggleTaskRequested: function(taskId, isOpen) {
                        root.runMutation(isOpen ? "done" : "reopen", { id: taskId })
                    }
                    onSetStatusRequested: function(taskId, status) {
                        root.runMutation("status", { id: taskId, status: status })
                    }
                    onEditTaskRequested: function(taskId, patch) {
                        var params = { id: taskId }
                        if (patch.due !== undefined)
                            params.due = patch.due
                        if (patch.priority !== undefined)
                            params.priority = patch.priority
                        root.runMutation("edit", params)
                    }
                    onRestorePanelFocus: Qt.callLater(function() { keys.forceActiveFocus() })
                    onReveal: function(top, bottom) {
                        if (!scroller.interactive)
                            return
                        var low = Math.max(0, bottom - scroller.height + Style.space(6))
                        var high = Math.max(0, top - Style.space(6))
                        scroller.contentY = Math.min(
                            Math.max(0, scroller.contentHeight - scroller.height),
                            Math.max(low, Math.min(scroller.contentY, high))
                        )
                    }
                }
            }
        }
    }
}
