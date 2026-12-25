pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Column {
    id: root

    property var tasks: []
    property var lists: []
    property bool available: true
    property string readError: ""
    property string writeError: ""
    property bool busy: false
    property bool refreshing: false
    property int selectedListId: 0
    property bool showDone: false
    property bool panelVisible: false
    property double nowMs: Date.now()

    // Interactive state
    property int cursor: -1
    property int expandedId: -1
    property int displayLimit: 60
    property bool adding: false
    property string draftTitle: ""
    property int draftListId: 0
    property string draftDueChoice: "none" // none | today | tomorrow | nextWeek
    property string draftPriority: "none"  // none | low | medium | high

    readonly property bool inputActive: adding && addField.activeFocus
    readonly property var summary: Model.summarize(tasks, selectedListId, nowMs)
    readonly property var visibleTasks: Model.filterTasks(tasks, selectedListId, showDone, nowMs)
    readonly property var displayedTasks: visibleTasks.length > displayLimit
        ? visibleTasks.slice(0, displayLimit) : visibleTasks
    readonly property int hiddenTaskCount: Math.max(0, visibleTasks.length - displayedTasks.length)
    readonly property bool hasLists: lists.length > 0
    readonly property bool multiList: lists.length > 1
    readonly property bool ready: available && hasLists
    readonly property string safeReadError: Model.readErrorKey(readError)
    readonly property string safeWriteError: Model.writeErrorKey(writeError)

    // Palette derived cleanly from the live Omarchy theme.
    readonly property color ink: Commons.Color.popups.text
    readonly property color paper: Commons.Color.popups.background
    readonly property color accent: Commons.Color.accent
    readonly property color quiet: mix(ink, paper, 0.62)
    readonly property color muted: mix(ink, paper, 0.45)
    readonly property color hair: mix(ink, paper, 0.13)
    readonly property color tint: mix(ink, paper, 0.045)
    readonly property color hoverTint: mix(ink, paper, 0.085)
    readonly property color activeTint: mix(accent, paper, 0.14)
    readonly property color urgentTone: mix(Commons.Color.urgent, ink, 0.78)
    readonly property color urgentBg: mix(Commons.Color.urgent, paper, 0.12)
    readonly property color warningTone: mix(Commons.Color.warning, ink, 0.68)
    readonly property color buttonInk: luminance(accent) > 0.48 ? "#121413" : "#ffffff"
    readonly property int rounding: Math.max(Style.space(4), Math.min(Style.cornerRadius, Style.space(10)))

    signal selectListRequested(int listId)
    signal refreshRequested()
    signal openAppRequested()
    signal dismissWriteError()
    signal addTaskRequested(string title, int listId, string due, string priority)
    signal toggleTaskRequested(int taskId, bool isOpen)
    signal setStatusRequested(int taskId, string status)
    signal editTaskRequested(int taskId, var patch)
    signal restorePanelFocus()
    signal reveal(real top, real bottom)

    spacing: Style.space(12)

    Commons.Translations {
        id: tr
        directory: Qt.resolvedUrl("i18n")
    }

    // Strict plain-text component so no untrusted CalDAV string is ever parsed as rich text.
    component PlainText: Text {
        textFormat: Text.PlainText
        font.family: Style.font.family
        color: root.ink
    }

    component ActionChip: Rectangle {
        id: chip
        property string label: ""
        property string iconGlyph: ""
        property color dotColor: "transparent"
        property bool active: false
        property bool danger: false
        property bool primary: false
        property bool disabled: false
        signal clicked()

        readonly property bool hot: chipMouse.containsMouse && !disabled
        readonly property real maxLabelWidth: Math.max(Style.space(80), root.width - Style.space(64))

        implicitWidth: chipRow.implicitWidth + Style.space(16)
        implicitHeight: Style.space(26)
        radius: Math.min(root.rounding, Style.space(7))
        opacity: disabled ? 0.45 : 1
        color: primary
            ? (hot ? root.mix(root.accent, root.ink, 0.85) : root.accent)
            : active
                ? root.activeTint
                : danger && hot
                    ? root.urgentBg
                    : hot
                        ? root.hoverTint
                        : root.tint
        border.width: 1
        border.color: primary
            ? root.accent
            : active
                ? root.mix(root.accent, root.paper, 0.55)
                : danger && hot
                    ? root.mix(Commons.Color.urgent, root.paper, 0.45)
                    : root.hair

        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: Style.space(5)

            Rectangle {
                visible: chip.dotColor.a > 0
                width: Style.space(7)
                height: Style.space(7)
                radius: width / 2
                color: chip.dotColor
                anchors.verticalCenter: parent.verticalCenter
            }

            PlainText {
                visible: chip.iconGlyph.length > 0
                text: chip.iconGlyph
                font.pixelSize: Style.font.bodySmall
                color: chip.primary
                    ? root.buttonInk
                    : chip.danger
                        ? root.urgentTone
                        : chip.active
                            ? root.accent
                            : root.quiet
                anchors.verticalCenter: parent.verticalCenter
            }

            PlainText {
                visible: chip.label.length > 0
                text: chip.label
                width: Math.min(implicitWidth, chip.maxLabelWidth)
                elide: Text.ElideRight
                font.pixelSize: Style.font.bodySmall
                font.bold: chip.primary || chip.active
                color: chip.primary
                    ? root.buttonInk
                    : chip.danger
                        ? root.urgentTone
                        : chip.active
                            ? root.ink
                            : root.quiet
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: !chip.disabled
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
        }
    }

    component HeaderIcon: Rectangle {
        id: hBtn
        property string glyph: ""
        property bool active: false
        property bool spinning: false
        property bool disabled: false
        signal clicked()

        readonly property bool hot: hMouse.containsMouse && !disabled

        width: Style.space(28)
        height: Style.space(28)
        radius: Math.min(root.rounding, Style.space(7))
        opacity: disabled ? 0.45 : 1
        color: active ? root.activeTint : (hot ? root.hoverTint : "transparent")
        border.width: active || hot ? 1 : 0
        border.color: active ? root.mix(root.accent, root.paper, 0.45) : root.hair

        PlainText {
            anchors.centerIn: parent
            text: hBtn.glyph
            font.pixelSize: Style.font.icon
            color: hBtn.active ? root.accent : (hBtn.hot ? root.ink : root.quiet)

            RotationAnimator on rotation {
                running: hBtn.spinning && Style.duration(900) > 0
                from: 0
                to: 360
                duration: Style.duration(900)
                loops: Animation.Infinite
            }
        }

        MouseArea {
            id: hMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: !hBtn.disabled
            cursorShape: Qt.PointingHandCursor
            onClicked: hBtn.clicked()
        }
    }

    function mix(a, b, weight) {
        return Qt.rgba(
            a.r * weight + b.r * (1 - weight),
            a.g * weight + b.g * (1 - weight),
            a.b * weight + b.b * (1 - weight),
            1
        )
    }

    function luminance(c) {
        return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
    }

    function fmtNum(n) {
        return Commons.I18n.formatNumber(n, 0)
    }

    function resolveDueChoice(choice) {
        if (choice === "today")
            return Model.localDateString(nowMs, 0)
        if (choice === "tomorrow")
            return Model.localDateString(nowMs, 1)
        if (choice === "nextWeek")
            return Model.localDateString(nowMs, 7)
        return ""
    }

    function formatShortDate(dueDateStr, dueMsVal, hasTime) {
        if (!dueDateStr)
            return ""
        var locale = Qt.locale(Commons.I18n.formatLocale)
        var parts = dueDateStr.split("-")
        var dt = (hasTime && dueMsVal > 0)
            ? new Date(dueMsVal)
            : new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10))
        var day = dt.toLocaleDateString(locale, tr.t("date"))
        if (hasTime && dueMsVal > 0) {
            var time = dt.toLocaleTimeString(locale, "HH:mm")
            return day + " " + time
        }
        return day
    }

    function dueLabel(task) {
        if (!task || !task.dueDate)
            return ""
        var kind = Model.dueKind(task, nowMs)
        var shortDate = formatShortDate(task.dueDate, task.dueMs, task.hasTime)
        if (kind === "overdue")
            return tr.t("due.overdue").arg(shortDate)
        if (kind === "today")
            return task.hasTime && task.dueMs > 0
                ? tr.t("due.today") + " " + new Date(task.dueMs).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
                : tr.t("due.today")
        if (kind === "tomorrow")
            return tr.t("due.tomorrow")
        return shortDate
    }

    function taskGlyph(task) {
        if (!task)
            return "󰄱"
        if (task.status === "completed" || task.completed)
            return "󰄲"
        if (task.status === "cancelled")
            return "󰍷"
        if (task.status === "in-process")
            return "󰦖"
        return "󰄱"
    }

    function statusSummaryText() {
        if (!available)
            return tr.t("status." + safeReadError)
        if (!hasLists)
            return tr.t("status.noLists")
        if (summary.open === 0)
            return tr.t("status.clear")
        var text = tr.tn("count.open", summary.open).arg(fmtNum(summary.open))
        if (summary.overdue > 0)
            text += " · " + tr.tn("count.overdue", summary.overdue).arg(fmtNum(summary.overdue))
        else if (summary.dueToday > 0)
            text += " · " + tr.tn("count.today", summary.dueToday).arg(fmtNum(summary.dueToday))
        return text
    }

    function hasListId(id) {
        if (id <= 0)
            return false
        for (var i = 0; i < lists.length; i++) {
            if (lists[i] && lists[i].id === id)
                return true
        }
        return false
    }

    function currentAddListId() {
        if (hasListId(draftListId))
            return draftListId
        if (hasListId(selectedListId))
            return selectedListId
        return lists.length > 0 ? lists[0].id : 0
    }

    function openAdd() {
        if (!ready)
            return
        adding = true
        if (!hasListId(draftListId))
            draftListId = hasListId(selectedListId) ? selectedListId : (lists.length > 0 ? lists[0].id : 0)
        Qt.callLater(function() {
            addField.forceActiveFocus()
            reveal(0, addBox.y + addBox.height)
        })
    }

    function closeAdd() {
        if (!adding)
            return
        adding = false
        draftListId = 0
        addField.focus = false
        restorePanelFocus()
    }

    function finishAdd() {
        draftTitle = ""
        draftListId = 0
        draftDueChoice = "none"
        draftPriority = "none"
        adding = false
        addField.focus = false
        restorePanelFocus()
    }

    onDraftTitleChanged: {
        if (addField.text !== draftTitle)
            addField.text = draftTitle
    }

    function submitAdd() {
        if (busy)
            return
        var title = Model.cleanSingleLine(addField.text)
        if (!title)
            return
        addTaskRequested(title, currentAddListId(), resolveDueChoice(draftDueChoice), draftPriority)
    }

    function resetNavigation() {
        cursor = -1
        expandedId = -1
        displayLimit = 60
    }

    function goBack() {
        if (adding) {
            closeAdd()
            return true
        }
        if (expandedId >= 0) {
            expandedId = -1
            return true
        }
        return false
    }

    function moveCursor(dx, dy) {
        if (!ready || displayedTasks.length === 0)
            return
        if (dy !== 0) {
            if (cursor < 0)
                cursor = dy > 0 ? 0 : displayedTasks.length - 1
            else
                cursor = Math.max(0, Math.min(displayedTasks.length - 1, cursor + dy))
            return
        }
        if (dx > 0 && cursor >= 0 && cursor < displayedTasks.length) {
            expandedId = displayedTasks[cursor].id
        } else if (dx < 0 && expandedId >= 0) {
            expandedId = -1
        }
    }

    function activateCursor() {
        if (busy || !ready || cursor < 0 || cursor >= displayedTasks.length)
            return
        var task = displayedTasks[cursor]
        if (!task || !task.canWrite)
            return
        toggleTaskRequested(task.id, task.open)
    }

    function shortcut(key) {
        var ch = String(key || "").toLowerCase()
        if (ch === "r") {
            refreshRequested()
        } else if (ch === "n" || ch === "/") {
            openAdd()
        } else if (ch === "o") {
            if (available || safeReadError !== "notInstalled")
                openAppRequested()
        } else if (ch === "d") {
            showDone = !showDone
            displayLimit = 60
            cursor = -1
        } else if (ch === "e" && cursor >= 0 && cursor < displayedTasks.length) {
            var id = displayedTasks[cursor].id
            expandedId = expandedId === id ? -1 : id
        }
    }

    function revealCursor() {
        if (!panelVisible || cursor < 0 || cursor >= taskRepeater.count)
            return
        var row = taskRepeater.itemAt(cursor)
        if (row && row.visible) {
            var top = row.mapToItem(root, 0, 0).y
            reveal(top, top + row.height)
        }
    }

    onCursorChanged: Qt.callLater(revealCursor)
    onExpandedIdChanged: Qt.callLater(revealCursor)
    onSelectedListIdChanged: {
        displayLimit = 60
        if (!adding)
            draftListId = 0
    }
    onDisplayedTasksChanged: {
        if (cursor >= displayedTasks.length)
            cursor = displayedTasks.length - 1
    }

    // 1. Header
    Item {
        id: header
        width: parent.width
        implicitHeight: Math.max(titleCol.implicitHeight, headerActions.implicitHeight)

        Column {
            id: titleCol
            anchors.left: parent.left
            anchors.right: headerActions.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            PlainText {
                width: parent.width
                text: tr.t("name")
                font.pixelSize: Style.font.subtitle
                font.bold: true
                elide: Text.ElideRight
            }

            PlainText {
                width: parent.width
                text: root.statusSummaryText()
                font.pixelSize: Style.font.bodySmall
                color: (!root.available || root.summary.overdue > 0) ? root.urgentTone : root.quiet
                elide: Text.ElideRight
            }
        }

        Row {
            id: headerActions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            HeaderIcon {
                visible: root.ready
                glyph: "󰐕"
                active: root.adding
                disabled: root.busy
                onClicked: root.adding ? root.closeAdd() : root.openAdd()
            }

            HeaderIcon {
                glyph: "󰑐"
                spinning: root.refreshing
                disabled: root.refreshing
                onClicked: root.refreshRequested()
            }

            HeaderIcon {
                visible: root.available || root.safeReadError !== "notInstalled"
                glyph: "󰏌"
                onClicked: root.openAppRequested()
            }
        }
    }

    // 2. Write-error banner (e.g. OmaCal not running on write)
    Rectangle {
        id: writeBanner
        visible: root.writeError.length > 0
        width: parent.width
        implicitHeight: bannerCol.implicitHeight + Style.space(18)
        radius: root.rounding
        color: root.urgentBg
        border.width: 1
        border.color: root.mix(Commons.Color.urgent, root.paper, 0.42)

        Column {
            id: bannerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.space(10)
            spacing: Style.space(8)

            Item {
                width: parent.width
                implicitHeight: Math.max(bannerText.implicitHeight, Style.space(20))

                PlainText {
                    id: bannerText
                    anchors.left: parent.left
                    anchors.right: dismissIcon.left
                    anchors.rightMargin: Style.space(6)
                    anchors.verticalCenter: parent.verticalCenter
                    text: tr.t("banner." + root.safeWriteError)
                    font.pixelSize: Style.font.bodySmall
                    color: root.urgentTone
                    wrapMode: Text.WordWrap
                }

                HeaderIcon {
                    id: dismissIcon
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(22)
                    height: Style.space(22)
                    glyph: "󰅖"
                    onClicked: root.dismissWriteError()
                }
            }

            Row {
                visible: root.safeWriteError === "notRunning"
                spacing: Style.space(8)

                ActionChip {
                    iconGlyph: "󰏌"
                    label: tr.t("action.openApp")
                    primary: true
                    onClicked: root.openAppRequested()
                }
            }
        }
    }

    // 3. Filter bar (List pills + Show-done toggle)
    Item {
        visible: root.ready && (root.multiList || root.summary.done > 0 || root.showDone)
        width: parent.width
        implicitHeight: filterFlow.implicitHeight

        Flow {
            id: filterFlow
            width: parent.width
            spacing: Style.space(6)

            ActionChip {
                visible: root.multiList
                label: tr.t("filter.allLists")
                active: root.selectedListId === 0
                onClicked: root.selectListRequested(0)
            }

            Repeater {
                model: root.multiList ? root.lists : []
                delegate: ActionChip {
                    required property var modelData
                    label: modelData.name
                    dotColor: modelData.color || root.accent
                    active: root.selectedListId === modelData.id
                    onClicked: root.selectListRequested(modelData.id)
                }
            }

            ActionChip {
                visible: root.summary.done > 0 || root.showDone
                iconGlyph: root.showDone ? "󰄲" : "󰄱"
                label: root.summary.done > 0
                    ? tr.t("filter.done") + " (" + root.fmtNum(root.summary.done) + ")"
                    : tr.t("filter.done")
                active: root.showDone
                onClicked: {
                    root.showDone = !root.showDone
                    root.cursor = -1
                }
            }
        }
    }

    // 4. Quick-Add Drawer
    Rectangle {
        id: addBox
        visible: root.ready && root.adding
        width: parent.width
        implicitHeight: addCol.implicitHeight + Style.space(20)
        radius: root.rounding
        color: root.tint
        border.width: 1
        border.color: root.mix(root.accent, root.paper, 0.35)
        opacity: visible ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: Style.duration(160)
                easing.type: Easing.OutCubic
            }
        }

        Column {
            id: addCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.space(10)
            spacing: Style.space(10)

            TextField {
                id: addField
                width: parent.width
                foreground: root.ink
                placeholderText: tr.t("add.placeholder")
                maximumLength: Model.MAX_TITLE_LENGTH
                onTextChanged: root.draftTitle = text
                onAccepted: root.submitAdd()
                Keys.onEscapePressed: root.closeAdd()
            }

            // List picker (only if multiple lists exist)
            Column {
                visible: root.multiList
                width: parent.width
                spacing: Style.space(5)

                PlainText {
                    text: tr.t("add.list")
                    font.pixelSize: Style.font.caption
                    color: root.muted
                }

                Flow {
                    width: parent.width
                    spacing: Style.space(5)

                    Repeater {
                        model: root.lists
                        delegate: ActionChip {
                            required property var modelData
                            label: modelData.name
                            dotColor: modelData.color || root.accent
                            active: root.currentAddListId() === modelData.id
                            onClicked: root.draftListId = modelData.id
                        }
                    }
                }
            }

            // Due quick choices
            Column {
                width: parent.width
                spacing: Style.space(5)

                PlainText {
                    text: tr.t("add.due")
                    font.pixelSize: Style.font.caption
                    color: root.muted
                }

                Flow {
                    width: parent.width
                    spacing: Style.space(5)

                    ActionChip {
                        label: tr.t("due.none")
                        active: root.draftDueChoice === "none"
                        onClicked: root.draftDueChoice = "none"
                    }
                    ActionChip {
                        label: tr.t("due.today")
                        active: root.draftDueChoice === "today"
                        onClicked: root.draftDueChoice = "today"
                    }
                    ActionChip {
                        label: tr.t("due.tomorrow")
                        active: root.draftDueChoice === "tomorrow"
                        onClicked: root.draftDueChoice = "tomorrow"
                    }
                    ActionChip {
                        label: tr.t("due.nextWeek")
                        active: root.draftDueChoice === "nextWeek"
                        onClicked: root.draftDueChoice = "nextWeek"
                    }
                }
            }

            // Priority quick choices
            Column {
                width: parent.width
                spacing: Style.space(5)

                PlainText {
                    text: tr.t("add.priority")
                    font.pixelSize: Style.font.caption
                    color: root.muted
                }

                Flow {
                    width: parent.width
                    spacing: Style.space(5)

                    ActionChip {
                        label: tr.t("priority.none")
                        active: root.draftPriority === "none"
                        onClicked: root.draftPriority = "none"
                    }
                    ActionChip {
                        label: tr.t("priority.low")
                        active: root.draftPriority === "low"
                        onClicked: root.draftPriority = "low"
                    }
                    ActionChip {
                        label: tr.t("priority.medium")
                        active: root.draftPriority === "medium"
                        onClicked: root.draftPriority = "medium"
                    }
                    ActionChip {
                        label: tr.t("priority.high")
                        active: root.draftPriority === "high"
                        onClicked: root.draftPriority = "high"
                    }
                }
            }

            // Submit / Cancel row
            Row {
                spacing: Style.space(8)

                ActionChip {
                    iconGlyph: "󰐕"
                    label: tr.t("action.addSubmit")
                    primary: true
                    disabled: root.busy || Model.cleanSingleLine(addField.text).length === 0
                    onClicked: root.submitAdd()
                }

                ActionChip {
                    label: tr.t("action.cancel")
                    onClicked: root.closeAdd()
                }
            }
        }
    }

    // 5. Error or No-Lists empty card
    Rectangle {
        visible: !root.ready
        width: parent.width
        implicitHeight: stateCol.implicitHeight + Style.space(28)
        radius: root.rounding
        color: root.tint
        border.width: 1
        border.color: root.hair

        Column {
            id: stateCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.space(14)
            spacing: Style.space(8)

            PlainText {
                width: parent.width
                text: !root.available
                    ? tr.t("error." + root.safeReadError + ".title")
                    : tr.t("empty.noLists.title")
                font.pixelSize: Style.font.body
                font.bold: true
                wrapMode: Text.WordWrap
            }

            PlainText {
                width: parent.width
                text: !root.available
                    ? tr.t("error." + root.safeReadError + ".body")
                    : tr.t("empty.noLists.body")
                font.pixelSize: Style.font.bodySmall
                color: root.quiet
                wrapMode: Text.WordWrap
            }

            Row {
                spacing: Style.space(8)

                ActionChip {
                    visible: root.safeReadError !== "notInstalled" || root.available
                    iconGlyph: "󰏌"
                    label: tr.t("action.openApp")
                    primary: true
                    onClicked: root.openAppRequested()
                }

                ActionChip {
                    iconGlyph: "󰑐"
                    label: tr.t("action.refresh")
                    disabled: root.refreshing
                    onClicked: root.refreshRequested()
                }
            }
        }
    }

    // 6. All-clear empty card
    Rectangle {
        visible: root.ready && root.visibleTasks.length === 0
        width: parent.width
        implicitHeight: clearCol.implicitHeight + Style.space(28)
        radius: root.rounding
        color: root.tint
        border.width: 1
        border.color: root.hair

        Column {
            id: clearCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.space(14)
            spacing: Style.space(8)

            PlainText {
                width: parent.width
                text: tr.t("empty.clear.title")
                font.pixelSize: Style.font.body
                font.bold: true
                wrapMode: Text.WordWrap
            }

            PlainText {
                width: parent.width
                text: tr.t("empty.clear.body")
                font.pixelSize: Style.font.bodySmall
                color: root.quiet
                wrapMode: Text.WordWrap
            }

            Row {
                visible: !root.adding
                spacing: Style.space(8)

                ActionChip {
                    iconGlyph: "󰐕"
                    label: tr.t("action.add")
                    primary: true
                    onClicked: root.openAdd()
                }
            }
        }
    }

    // 7. Task list
    Column {
        id: listCol
        visible: root.ready && root.visibleTasks.length > 0
        width: parent.width
        spacing: Style.space(6)

        Repeater {
            id: taskRepeater
            model: root.displayedTasks

            delegate: Rectangle {
                id: rowCard
                required property var modelData
                required property int index

                readonly property bool isSelected: root.cursor === index
                readonly property bool isExpanded: root.expandedId === modelData.id
                readonly property bool isHot: rowMouse.containsMouse || checkMouse.containsMouse || isSelected
                readonly property string dueKindStr: Model.dueKind(modelData, root.nowMs)
                readonly property string dueTextStr: root.dueLabel(modelData)
                readonly property string listDot: modelData.color || Model.listColor(root.lists, modelData.listId)
                readonly property bool showMeta: dueTextStr.length > 0
                    || modelData.priorityLevel !== "none"
                    || modelData.status === "in-process"
                    || modelData.status === "cancelled"
                    || (root.multiList && root.selectedListId === 0 && modelData.list.length > 0)

                width: listCol.width
                implicitHeight: rowCol.implicitHeight + Style.space(16)
                radius: root.rounding
                color: isExpanded
                    ? root.mix(root.accent, root.paper, 0.08)
                    : isSelected
                        ? root.activeTint
                        : isHot
                            ? root.hoverTint
                            : root.tint
                border.width: 1
                border.color: (isSelected || isExpanded)
                    ? root.mix(root.accent, root.paper, 0.45)
                    : (dueKindStr === "overdue" ? root.mix(Commons.Color.urgent, root.paper, 0.35) : root.hair)

                Column {
                    id: rowCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Style.space(8)
                    spacing: Style.space(8)

                    Item {
                        width: parent.width
                        implicitHeight: Math.max(Style.space(24), bodyCol.implicitHeight)

                        // Checkbox target
                        Item {
                            id: checkBox
                            anchors.left: parent.left
                            anchors.top: parent.top
                            width: Style.space(24)
                            height: Style.space(24)

                            PlainText {
                                anchors.centerIn: parent
                                text: root.taskGlyph(rowCard.modelData)
                                font.pixelSize: Style.font.icon + 2
                                color: !rowCard.modelData.open
                                    ? root.muted
                                    : rowCard.dueKindStr === "overdue"
                                        ? root.urgentTone
                                        : rowCard.modelData.priorityLevel === "high"
                                            ? root.urgentTone
                                            : rowCard.modelData.status === "in-process"
                                                ? root.accent
                                                : (checkMouse.containsMouse ? root.accent : root.quiet)
                            }

                            MouseArea {
                                id: checkMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.busy && rowCard.modelData.canWrite
                                cursorShape: rowCard.modelData.canWrite ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root.toggleTaskRequested(rowCard.modelData.id, rowCard.modelData.open)
                            }
                        }

                        // Title + metadata (clicking toggles inline details)
                        Column {
                            id: bodyCol
                            anchors.left: checkBox.right
                            anchors.leftMargin: Style.space(8)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(4)

                            PlainText {
                                width: parent.width
                                text: rowCard.modelData.summary
                                font.pixelSize: Style.font.body
                                font.strikeout: !rowCard.modelData.open
                                color: rowCard.modelData.open ? root.ink : root.muted
                                wrapMode: Text.Wrap
                                maximumLineCount: rowCard.isExpanded ? 6 : 2
                                elide: Text.ElideRight
                            }

                            Flow {
                                visible: rowCard.showMeta
                                width: parent.width
                                spacing: Style.space(8)

                                // Due badge
                                PlainText {
                                    visible: rowCard.dueTextStr.length > 0
                                    text: "󰃭 " + rowCard.dueTextStr
                                    font.pixelSize: Style.font.caption
                                    font.bold: rowCard.dueKindStr === "overdue" || rowCard.dueKindStr === "today"
                                    color: rowCard.dueKindStr === "overdue"
                                        ? root.urgentTone
                                        : rowCard.dueKindStr === "today"
                                            ? root.accent
                                            : root.quiet
                                }

                                // Priority badge
                                PlainText {
                                    visible: rowCard.modelData.priorityLevel !== "none"
                                    text: "󰈻 " + tr.t("priority." + rowCard.modelData.priorityLevel)
                                    font.pixelSize: Style.font.caption
                                    color: rowCard.modelData.priorityLevel === "high"
                                        ? root.urgentTone
                                        : rowCard.modelData.priorityLevel === "medium"
                                            ? root.warningTone
                                            : root.muted
                                }

                                // In-process / Cancelled badge
                                PlainText {
                                    visible: rowCard.modelData.status === "in-process"
                                        || rowCard.modelData.status === "cancelled"
                                    text: rowCard.modelData.status === "in-process"
                                        ? tr.t("task.inProgress")
                                        : tr.t("task.cancelled")
                                    font.pixelSize: Style.font.caption
                                    color: rowCard.modelData.status === "in-process" ? root.accent : root.muted
                                }

                                // List indicator when showing all lists
                                Row {
                                    visible: root.multiList && root.selectedListId === 0
                                        && rowCard.modelData.list.length > 0
                                    spacing: Style.space(4)

                                    Rectangle {
                                        width: Style.space(6)
                                        height: Style.space(6)
                                        radius: width / 2
                                        color: rowCard.listDot || root.accent
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        text: rowCard.modelData.list
                                        width: Math.min(implicitWidth, Math.max(Style.space(80), bodyCol.width - Style.space(20)))
                                        elide: Text.ElideRight
                                        font.pixelSize: Style.font.caption
                                        color: root.muted
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.left: checkBox.right
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.cursor = rowCard.index
                            onClicked: {
                                root.cursor = rowCard.index
                                root.expandedId = rowCard.isExpanded ? -1 : rowCard.modelData.id
                            }
                        }
                    }

                    // Lazy-loaded inline details & quick actions so collapsed rows stay lightweight.
                    Loader {
                        active: rowCard.isExpanded
                        visible: active
                        width: parent.width
                        sourceComponent: Column {
                            width: parent ? parent.width : 0
                            spacing: Style.space(8)

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: root.hair
                            }

                            PlainText {
                                visible: rowCard.modelData.notes.length > 0
                                width: parent.width
                                text: rowCard.modelData.notes
                                font.pixelSize: Style.font.bodySmall
                                color: root.quiet
                                wrapMode: Text.WordWrap
                            }

                            PlainText {
                                visible: !rowCard.modelData.canWrite
                                width: parent.width
                                text: tr.t("task.readOnly")
                                font.pixelSize: Style.font.caption
                                color: root.muted
                            }

                            // Status actions
                            Flow {
                                visible: rowCard.modelData.canWrite
                                width: parent.width
                                spacing: Style.space(5)

                                ActionChip {
                                    iconGlyph: rowCard.modelData.open ? "󰄬" : "󰑐"
                                    label: rowCard.modelData.open ? tr.t("action.done") : tr.t("action.reopen")
                                    primary: rowCard.modelData.open
                                    disabled: root.busy
                                    onClicked: root.toggleTaskRequested(rowCard.modelData.id, rowCard.modelData.open)
                                }

                                ActionChip {
                                    visible: rowCard.modelData.open && rowCard.modelData.status !== "in-process"
                                    iconGlyph: "󰦖"
                                    label: tr.t("action.inProgress")
                                    disabled: root.busy
                                    onClicked: root.setStatusRequested(rowCard.modelData.id, "in-process")
                                }

                                ActionChip {
                                    visible: rowCard.modelData.open
                                    iconGlyph: "󰍷"
                                    label: tr.t("action.cancelTask")
                                    danger: true
                                    disabled: root.busy
                                    onClicked: root.setStatusRequested(rowCard.modelData.id, "cancelled")
                                }
                            }

                            // Quick Due edit
                            Flow {
                                visible: rowCard.modelData.canWrite && rowCard.modelData.open
                                width: parent.width
                                spacing: Style.space(5)

                                ActionChip {
                                    label: tr.t("due.today")
                                    active: rowCard.modelData.dueDate === Model.localDateString(root.nowMs, 0)
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, {
                                        due: Model.localDateString(root.nowMs, 0)
                                    })
                                }
                                ActionChip {
                                    label: tr.t("due.tomorrow")
                                    active: rowCard.modelData.dueDate === Model.localDateString(root.nowMs, 1)
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, {
                                        due: Model.localDateString(root.nowMs, 1)
                                    })
                                }
                                ActionChip {
                                    label: tr.t("due.nextWeek")
                                    active: rowCard.modelData.dueDate === Model.localDateString(root.nowMs, 7)
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, {
                                        due: Model.localDateString(root.nowMs, 7)
                                    })
                                }
                                ActionChip {
                                    visible: rowCard.modelData.dueDate.length > 0
                                    label: tr.t("due.none")
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, { due: "none" })
                                }
                            }

                            // Quick Priority edit
                            Flow {
                                visible: rowCard.modelData.canWrite && rowCard.modelData.open
                                width: parent.width
                                spacing: Style.space(5)

                                ActionChip {
                                    label: tr.t("priority.high")
                                    active: rowCard.modelData.priorityLevel === "high"
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, { priority: "high" })
                                }
                                ActionChip {
                                    label: tr.t("priority.medium")
                                    active: rowCard.modelData.priorityLevel === "medium"
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, { priority: "medium" })
                                }
                                ActionChip {
                                    label: tr.t("priority.low")
                                    active: rowCard.modelData.priorityLevel === "low"
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, { priority: "low" })
                                }
                                ActionChip {
                                    label: tr.t("priority.none")
                                    active: rowCard.modelData.priorityLevel === "none"
                                    disabled: root.busy
                                    onClicked: root.editTaskRequested(rowCard.modelData.id, { priority: "none" })
                                }
                            }
                        }
                    }
                }
            }
        }

        ActionChip {
            visible: root.hiddenTaskCount > 0
            label: tr.tn("action.showMore", root.hiddenTaskCount).arg(root.fmtNum(root.hiddenTaskCount))
            onClicked: root.displayLimit += 60
        }
    }

    // 8. Compact footer keyboard hint
    PlainText {
        visible: root.ready
        width: parent.width
        text: tr.t("hint.keys")
        font.pixelSize: Style.font.caption
        color: root.muted
        wrapMode: Text.WordWrap
    }
}
