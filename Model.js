// Pure data model, validation, sorting, and CLI argument builder for OmaCal Tasks.
// Kept free of QML/Qt globals so it runs identically inside Quickshell and Node tests.

var MAX_PAYLOAD_BYTES = 4194304;
var MAX_TASKS = 500;
var MAX_LISTS = 64;
var MAX_TITLE_LENGTH = 240;
var MAX_NOTES_LENGTH = 1000;
var MAX_LIST_NAME_LENGTH = 80;
var MAX_TOOLTIP_LENGTH = 180;

var STATUSES = ["needs-action", "in-process", "completed", "cancelled"];
var PRIORITY_LEVELS = ["none", "low", "medium", "high"];
var READ_ERROR_KEYS = ["notInstalled", "noDatabase", "invalidOutput", "commandFailed"];
var WRITE_ERROR_KEYS = ["notRunning", "refused", "invalidInput", "notInstalled", "commandFailed"];
var REFRESH_OPTIONS = [0, 1, 5, 15, 30];

var DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
var COLOR_RE = /^#[0-9a-fA-F]{6}$/;

function positiveInt(value, max) {
    if (typeof value !== "number" || !isFinite(value) || value < 1)
        return 0;
    var n = Math.floor(value);
    if (n !== value)
        return 0;
    return n <= (max || 2147483647) ? n : 0;
}

function nonNegInt(value, max) {
    if (typeof value !== "number" || !isFinite(value) || value < 0)
        return 0;
    var n = Math.floor(value);
    return n <= (max || 9007199254740991) ? n : 0;
}

function timestampMs(value) {
    if (typeof value !== "number" || !isFinite(value))
        return 0;
    var n = Math.floor(value);
    // Allow reasonable calendar dates from 1970 to 2200.
    if (n <= 0 || n > 7258118400000)
        return 0;
    return n;
}

// Neutralizes markup, control characters, and bidi overrides for sinks where
// Text.PlainText cannot be guaranteed (e.g. shared tooltips or notifications).
function safe(text, maxLen) {
    if (typeof text !== "string")
        return "";
    var limit = maxLen || MAX_TOOLTIP_LENGTH;
    return text
        .replace(/[<>&\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/g, " ")
        .replace(/\s+/g, " ")
        .trim()
        .slice(0, limit);
}

// Cleans untrusted text for display in Text.PlainText elements: strips control
// characters and bidi overrides while keeping normal characters readable.
function cleanSingleLine(text, maxLen) {
    if (typeof text !== "string")
        return "";
    return text
        .replace(/[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/g, " ")
        .replace(/\s+/g, " ")
        .trim()
        .slice(0, maxLen || MAX_TITLE_LENGTH);
}

function cleanMultiLine(text, maxLen) {
    if (typeof text !== "string")
        return "";
    return text
        .replace(/\r\n/g, "\n")
        .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/g, "")
        .trim()
        .slice(0, maxLen || MAX_NOTES_LENGTH);
}

function cleanColor(value) {
    if (typeof value === "string" && COLOR_RE.test(value))
        return value.toLowerCase();
    return "";
}

function priorityLevel(priority) {
    var p = nonNegInt(priority, 9);
    if (p >= 1 && p <= 4)
        return "high";
    if (p === 5)
        return "medium";
    if (p >= 6 && p <= 9)
        return "low";
    return "none";
}

function priorityRank(priority) {
    var p = nonNegInt(priority, 9);
    if (p >= 1 && p <= 4)
        return 0;
    if (p === 5)
        return 1;
    if (p >= 6 && p <= 9)
        return 2;
    return 3;
}

function isOpen(task) {
    if (!task)
        return false;
    return !task.completed && task.status !== "completed" && task.status !== "cancelled";
}

function parseDueDatePart(due) {
    if (typeof due !== "string")
        return "";
    var head = due.slice(0, 10);
    return DATE_RE.test(head) ? head : "";
}

function isValidDateString(value) {
    if (typeof value !== "string" || !DATE_RE.test(value))
        return false;
    var parts = value.split("-");
    var y = parseInt(parts[0], 10);
    var m = parseInt(parts[1], 10);
    var d = parseInt(parts[2], 10);
    if (y < 1970 || y > 2200 || m < 1 || m > 12 || d < 1 || d > 31)
        return false;
    var dt = new Date(y, m - 1, d);
    return dt.getFullYear() === y && dt.getMonth() === m - 1 && dt.getDate() === d;
}

function localDateString(nowMs, offsetDays) {
    var base = new Date(timestampMs(nowMs) || Date.now());
    // Use local noon before adding days to avoid midnight DST transition jumps.
    base.setHours(12, 0, 0, 0);
    if (offsetDays)
        base.setDate(base.getDate() + offsetDays);
    var y = String(base.getFullYear());
    var m = String(base.getMonth() + 1);
    var d = String(base.getDate());
    return y + "-" + (m.length < 2 ? "0" + m : m) + "-" + (d.length < 2 ? "0" + d : d);
}

function msUntilNextMidnight(nowMs) {
    var now = timestampMs(nowMs) || Date.now();
    var next = new Date(now);
    next.setHours(24, 0, 2, 0);
    var diff = next.getTime() - now;
    return diff > 1000 ? diff : 60000;
}

function dueKind(task, nowMs) {
    if (!task || !task.dueDate)
        return "none";
    if (!isOpen(task))
        return "scheduled";
    if (task.overdue)
        return "overdue";
    var now = timestampMs(nowMs) || Date.now();
    if (task.hasTime && task.dueMs > 0 && task.dueMs < now)
        return "overdue";
    var today = localDateString(now, 0);
    if (task.dueDate < today)
        return "overdue";
    if (task.dueDate === today)
        return "today";
    var tomorrow = localDateString(now, 1);
    if (task.dueDate === tomorrow)
        return "tomorrow";
    return "upcoming";
}

function normalizeList(raw) {
    if (!raw || typeof raw !== "object")
        return null;
    var id = positiveInt(raw.id);
    if (!id)
        return null;
    var name = cleanSingleLine(raw.name, MAX_LIST_NAME_LENGTH);
    if (!name)
        return null;
    return {
        id: id,
        name: name,
        color: cleanColor(raw.color),
        onThisDevice: raw.onThisDevice === true,
        open: nonNegInt(raw.open, MAX_TASKS)
    };
}

function normalizeTask(raw) {
    if (!raw || typeof raw !== "object")
        return null;
    var id = positiveInt(raw.id);
    if (!id)
        return null;
    var summary = cleanSingleLine(raw.summary, MAX_TITLE_LENGTH);
    if (!summary)
        return null;
    var status = typeof raw.status === "string" && STATUSES.indexOf(raw.status) >= 0
        ? raw.status
        : (raw.completed === true ? "completed" : "needs-action");
    var completed = raw.completed === true || status === "completed";
    var dueMs = timestampMs(raw.dueMs);
    var hasTime = typeof raw.due === "string" && raw.due.indexOf("T") === 10 && raw.dueAllDay !== true;
    var dueDate = (hasTime && dueMs > 0) ? localDateString(dueMs, 0) : parseDueDatePart(raw.due);
    var listId = positiveInt(raw.listId !== undefined ? raw.listId : raw.calendarId);
    var listName = cleanSingleLine(raw.list !== undefined ? raw.list : raw.calendar, MAX_LIST_NAME_LENGTH);
    var priority = nonNegInt(raw.priority, 9);
    var open = !completed && status !== "cancelled";
    return {
        id: id,
        summary: summary,
        notes: cleanMultiLine(raw.notes, MAX_NOTES_LENGTH),
        due: dueDate ? raw.due.slice(0, 40) : "",
        dueDate: dueDate,
        dueMs: dueMs,
        dueAllDay: raw.dueAllDay === true || !hasTime,
        hasTime: hasTime,
        overdue: open && raw.overdue === true,
        completed: completed,
        open: open,
        status: status,
        priority: priority,
        priorityLevel: priorityLevel(priority),
        list: listName,
        listId: listId,
        color: cleanColor(raw.color),
        canWrite: raw.canWrite !== false
    };
}

function parseEnvelope(raw) {
    if (typeof raw !== "string" || raw.length === 0 || raw.length > MAX_PAYLOAD_BYTES)
        return { ok: false, errorCode: "invalid_json", errorMessage: "" };
    try {
        var doc = JSON.parse(raw);
        if (!doc || typeof doc !== "object")
            return { ok: false, errorCode: "invalid_json", errorMessage: "" };
        if (doc.ok === true)
            return { ok: true, data: doc.data };
        var err = doc.error && typeof doc.error === "object" ? doc.error : {};
        return {
            ok: false,
            errorCode: typeof err.code === "string" ? safe(err.code, 48) : "unknown",
            errorMessage: typeof err.message === "string" ? safe(err.message, 160) : ""
        };
    } catch (e) {
        return { ok: false, errorCode: "invalid_json", errorMessage: "" };
    }
}

function parseTasks(raw) {
    var env = parseEnvelope(raw);
    if (!env.ok)
        return env;
    if (!Array.isArray(env.data))
        return { ok: false, errorCode: "invalid_json", errorMessage: "" };
    var out = [];
    var seen = Object.create(null);
    var limit = Math.min(env.data.length, MAX_TASKS);
    for (var i = 0; i < limit; i++) {
        var row = normalizeTask(env.data[i]);
        if (row && !seen[row.id]) {
            seen[row.id] = true;
            out.push(row);
        }
    }
    return { ok: true, tasks: out };
}

function parseLists(raw) {
    var env = parseEnvelope(raw);
    if (!env.ok)
        return env;
    if (!Array.isArray(env.data))
        return { ok: false, errorCode: "invalid_json", errorMessage: "" };
    var out = [];
    var seen = Object.create(null);
    var limit = Math.min(env.data.length, MAX_LISTS);
    for (var i = 0; i < limit; i++) {
        var row = normalizeList(env.data[i]);
        if (row && !seen[row.id]) {
            seen[row.id] = true;
            out.push(row);
        }
    }
    return { ok: true, lists: out };
}

function sortTasks(tasks, nowMs) {
    if (!Array.isArray(tasks))
        return [];
    var copy = tasks.slice();
    var today = localDateString(nowMs, 0);
    var now = timestampMs(nowMs) || Date.now();
    copy.sort(function (a, b) {
        // 1. Open tasks before completed/cancelled tasks.
        if (a.open !== b.open)
            return a.open ? -1 : 1;

        if (a.open) {
            // 2. Overdue open tasks first.
            var aOver = a.overdue || (!!a.dueDate && a.dueDate < today) || (a.hasTime && a.dueMs > 0 && a.dueMs < now);
            var bOver = b.overdue || (!!b.dueDate && b.dueDate < today) || (b.hasTime && b.dueMs > 0 && b.dueMs < now);
            if (aOver !== bOver)
                return aOver ? -1 : 1;

            // 3. Dated open tasks before undated open tasks, earliest first.
            var aHasDue = !!a.dueDate;
            var bHasDue = !!b.dueDate;
            if (aHasDue !== bHasDue)
                return aHasDue ? -1 : 1;
            if (aHasDue && bHasDue) {
                if (a.dueDate !== b.dueDate)
                    return a.dueDate < b.dueDate ? -1 : 1;
                if (a.dueMs && b.dueMs && a.dueMs !== b.dueMs)
                    return a.dueMs - b.dueMs;
            }

            // 4. In-process tasks slightly above needs-action when same due bucket.
            var aInProg = a.status === "in-process";
            var bInProg = b.status === "in-process";
            if (aInProg !== bInProg)
                return aInProg ? -1 : 1;

            // 5. Higher priority first (1..4 high, 5 medium, 6..9 low, 0 none).
            var aRank = priorityRank(a.priority);
            var bRank = priorityRank(b.priority);
            if (aRank !== bRank)
                return aRank - bRank;
            if (a.priority !== b.priority && a.priority > 0 && b.priority > 0)
                return a.priority - b.priority;
        } else {
            // Completed before cancelled.
            if (a.status !== b.status)
                return a.status === "completed" ? -1 : 1;
        }

        // 6. Stable tie-break: newest id first for undated open tasks, else id asc.
        return b.id - a.id;
    });
    return copy;
}

function filterTasks(tasks, listId, showDone, nowMs) {
    if (!Array.isArray(tasks))
        return [];
    var filtered = [];
    for (var i = 0; i < tasks.length; i++) {
        var t = tasks[i];
        if (!t)
            continue;
        if (listId > 0 && t.listId !== listId)
            continue;
        if (!showDone && !t.open)
            continue;
        filtered.push(t);
    }
    return sortTasks(filtered, nowMs);
}

function summarize(tasks, listId, nowMs) {
    var open = 0;
    var overdue = 0;
    var dueToday = 0;
    var done = 0;
    var today = localDateString(nowMs, 0);
    var now = timestampMs(nowMs) || Date.now();
    if (Array.isArray(tasks)) {
        for (var i = 0; i < tasks.length; i++) {
            var t = tasks[i];
            if (!t)
                continue;
            if (listId > 0 && t.listId !== listId)
                continue;
            if (t.open) {
                open++;
                if (t.overdue || (t.dueDate && t.dueDate < today) || (t.hasTime && t.dueMs > 0 && t.dueMs < now))
                    overdue++;
                else if (t.dueDate === today)
                    dueToday++;
            } else {
                done++;
            }
        }
    }
    return {
        open: open,
        overdue: overdue,
        dueToday: dueToday,
        done: done,
        total: open + done
    };
}

function findListByName(lists, name) {
    if (!Array.isArray(lists) || typeof name !== "string" || !name.trim())
        return 0;
    var target = name.trim().toLowerCase();
    for (var i = 0; i < lists.length; i++) {
        if (lists[i] && lists[i].name.toLowerCase() === target)
            return lists[i].id;
    }
    return 0;
}

function listColor(lists, listId) {
    if (!Array.isArray(lists) || !listId)
        return "";
    for (var i = 0; i < lists.length; i++) {
        if (lists[i] && lists[i].id === listId)
            return lists[i].color || "";
    }
    return "";
}

function refreshIntervalMs(minutes) {
    if (typeof minutes !== "number" || !isFinite(minutes))
        return 0;
    var n = Math.floor(minutes);
    if (n <= 0)
        return 0;
    // Clamp between 1 and 60 minutes if user passes a custom value in shell.json.
    return Math.min(60, Math.max(1, n)) * 60000;
}

// Builds safe argv arrays for `omacal` without ever touching a shell.
function args(op, params) {
    var p = params || {};
    if (op === "tasks")
        return ["tasks", "--all", "--json"];
    if (op === "lists")
        return ["tasks", "lists", "--json"];
    if (op === "add") {
        var title = cleanSingleLine(p.title, MAX_TITLE_LENGTH);
        if (!title)
            return [];
        var cmd = ["tasks", "add", title];
        var listId = positiveInt(p.listId);
        if (listId)
            cmd.push("--list", String(listId));
        if (typeof p.due === "string" && isValidDateString(p.due))
            cmd.push("--due", p.due);
        if (typeof p.priority === "string" && PRIORITY_LEVELS.indexOf(p.priority) >= 0 && p.priority !== "none")
            cmd.push("--priority", p.priority);
        cmd.push("--json");
        return cmd;
    }
    var id = positiveInt(p.id);
    if (!id)
        return [];
    if (op === "done")
        return ["tasks", "done", String(id), "--json"];
    if (op === "reopen")
        return ["tasks", "reopen", String(id), "--json"];
    if (op === "status") {
        if (typeof p.status !== "string" || STATUSES.indexOf(p.status) < 0)
            return [];
        return ["tasks", "edit", String(id), "--status", p.status, "--json"];
    }
    if (op === "edit") {
        var editCmd = ["tasks", "edit", String(id)];
        var changed = false;
        if (typeof p.title === "string") {
            var cleanTitle = cleanSingleLine(p.title, MAX_TITLE_LENGTH);
            if (!cleanTitle)
                return [];
            editCmd.push("--title", cleanTitle);
            changed = true;
        }
        if (p.due === "none") {
            editCmd.push("--due", "none");
            changed = true;
        } else if (typeof p.due === "string" && isValidDateString(p.due)) {
            editCmd.push("--due", p.due);
            changed = true;
        }
        if (typeof p.priority === "string" && PRIORITY_LEVELS.indexOf(p.priority) >= 0) {
            editCmd.push("--priority", p.priority);
            changed = true;
        }
        if (!changed)
            return [];
        editCmd.push("--json");
        return editCmd;
    }
    return [];
}

function errorKey(exitCode, parsedError) {
    var code = parsedError && parsedError.errorCode ? parsedError.errorCode : "";
    if (exitCode === 127 || code === "not_installed")
        return "notInstalled";
    if (exitCode === 2 || code === "usage" || code === "invalid_input")
        return "invalidInput";
    if (exitCode === 3 || code === "no_database")
        return "noDatabase";
    if (exitCode === 5 || code === "not_running")
        return "notRunning";
    if (exitCode === 6 || code === "refused" || code === "conflict")
        return "refused";
    if (code === "invalid_json")
        return "invalidOutput";
    return "commandFailed";
}

function readErrorKey(key) {
    return typeof key === "string" && READ_ERROR_KEYS.indexOf(key) >= 0 ? key : "commandFailed";
}

function writeErrorKey(key) {
    return typeof key === "string" && WRITE_ERROR_KEYS.indexOf(key) >= 0 ? key : "commandFailed";
}

function stateKey(available, readError, hasLists, summary) {
    if (!available)
        return readErrorKey(readError);
    if (!hasLists)
        return "noLists";
    if (summary && summary.overdue > 0)
        return "overdue";
    if (summary && summary.open > 0)
        return "open";
    return "clear";
}

function barGlyph(state) {
    if (state === "notInstalled" || state === "noDatabase" || state === "commandFailed" || state === "invalidOutput")
        return "󰗖";
    if (state === "overdue")
        return "󰉹";
    if (state === "clear")
        return "󰄲";
    return "󰉹";
}

function tooltip(title, detail, extra) {
    var parts = [safe(title, 60)];
    var cleanDetail = safe(detail, 80);
    var cleanExtra = safe(extra, 60);
    if (cleanDetail)
        parts.push(cleanDetail);
    if (cleanExtra)
        parts.push(cleanExtra);
    return safe(parts.join(" · "), MAX_TOOLTIP_LENGTH);
}
