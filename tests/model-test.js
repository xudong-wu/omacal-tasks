/* Unit and adversarial input tests for Model.js */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const root = path.resolve(__dirname, "..");
const model = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(root, "Model.js"), "utf8"), model, { timeout: 1000 });
const unbox = (v) => JSON.parse(JSON.stringify(v));

// Fixed local timestamp: 2026-12-25 10:00 local time.
const NOW = new Date(2026, 11, 25, 10, 0, 0).getTime();

// 1. Date helpers
assert.equal(model.localDateString(NOW, 0), "2026-12-25");
assert.equal(model.localDateString(NOW, 1), "2026-12-26");
assert.equal(model.localDateString(NOW, 7), "2027-01-01");
assert.equal(model.isValidDateString("2026-12-25"), true);
assert.equal(model.isValidDateString("2026-02-29"), false);
assert.equal(model.isValidDateString("2024-02-29"), true);
assert.equal(model.isValidDateString("not-a-date"), false);
assert.equal(model.isValidDateString("2026-12-25; rm -rf /"), false);

// 2. Parsing lists
const listsRaw = JSON.stringify({
    ok: true,
    data: [
        { id: 1, name: "Personal", color: "#0088FF", onThisDevice: false, open: 4 },
        { id: 1, name: "Duplicate", color: "#111111", onThisDevice: false, open: 9 },
        { id: 2, name: "Work", color: "invalid-color", onThisDevice: true, open: 2 },
        { id: -5, name: "Invalid ID" },
        { id: 3, name: "   " }
    ]
});
const parsedLists = unbox(model.parseLists(listsRaw));
assert.equal(parsedLists.ok, true);
assert.equal(parsedLists.lists.length, 2);
assert.equal(parsedLists.lists[0].color, "#0088ff");
assert.equal(parsedLists.lists[1].color, "");
assert.equal(parsedLists.lists[1].onThisDevice, true);
assert.equal(model.findListByName(parsedLists.lists, "work"), 2);
assert.equal(model.findListByName(parsedLists.lists, "missing"), 0);

// 3. Parsing tasks + sorting order
const tasksRaw = JSON.stringify({
    ok: true,
    data: [
        { id: 10, summary: "Undated low", status: "needs-action", completed: false, priority: 9, listId: 1, list: "Personal", due: null, dueMs: null, dueAllDay: false, overdue: false, canWrite: true },
        { id: 11, summary: "Undated high", status: "needs-action", completed: false, priority: 1, listId: 1, list: "Personal", due: null, dueMs: null, dueAllDay: false, overdue: false, canWrite: true },
        { id: 12, summary: "Due tomorrow", status: "needs-action", completed: false, priority: 0, listId: 2, list: "Work", due: "2026-12-26", dueMs: null, dueAllDay: true, overdue: false, canWrite: true },
        { id: 13, summary: "Overdue item", status: "needs-action", completed: false, priority: 5, listId: 2, list: "Work", due: "2026-12-20", dueMs: null, dueAllDay: true, overdue: true, canWrite: true },
        { id: 14, summary: "Due today", status: "in-process", completed: false, priority: 0, listId: 1, list: "Personal", due: "2026-12-25", dueMs: null, dueAllDay: true, overdue: false, canWrite: true },
        { id: 15, summary: "Completed item", status: "completed", completed: true, priority: 1, listId: 1, list: "Personal", due: "2026-12-24", dueMs: null, dueAllDay: true, overdue: false, canWrite: true },
        { id: 16, summary: "Cancelled item", status: "cancelled", completed: false, priority: 0, listId: 1, list: "Personal", due: null, dueMs: null, dueAllDay: false, overdue: false, canWrite: true },
        { id: 17, summary: "Undated in progress", status: "in-process", completed: false, priority: 0, listId: 1, list: "Personal", due: null, dueMs: null, dueAllDay: false, overdue: false, canWrite: true },
        { id: 11, summary: "Duplicate ID ignored", status: "needs-action", completed: false, priority: 1, listId: 1, list: "Personal" }
    ]
});
const parsedTasks = unbox(model.parseTasks(tasksRaw));
assert.equal(parsedTasks.ok, true);
assert.equal(parsedTasks.tasks.length, 8);

const openSorted = unbox(model.filterTasks(parsedTasks.tasks, 0, false, NOW));
assert.deepEqual(
    openSorted.map((t) => t.id),
    [13, 14, 12, 17, 11, 10]
);

const allSorted = unbox(model.filterTasks(parsedTasks.tasks, 0, true, NOW));
assert.deepEqual(
    allSorted.map((t) => t.id),
    [13, 14, 12, 17, 11, 10, 15, 16]
);

const workOnly = unbox(model.filterTasks(parsedTasks.tasks, 2, true, NOW));
assert.deepEqual(workOnly.map((t) => t.id), [13, 12]);

// 4. Summaries & dueKind
const sum = unbox(model.summarize(parsedTasks.tasks, 0, NOW));
assert.deepEqual(sum, { open: 6, overdue: 1, dueToday: 1, done: 2, total: 8 });
assert.equal(model.dueKind(openSorted[0], NOW), "overdue");
assert.equal(model.dueKind(openSorted[1], NOW), "today");
assert.equal(model.dueKind(openSorted[2], NOW), "tomorrow");
assert.equal(model.dueKind(openSorted[3], NOW), "none");

// 5. CLI argv builder (strictly safe array output, rejects invalid inputs)
assert.deepEqual(unbox(model.args("tasks")), ["tasks", "--all", "--json"]);
assert.deepEqual(unbox(model.args("lists")), ["tasks", "lists", "--json"]);
assert.deepEqual(
    unbox(model.args("add", { title: "Write blog post", listId: 1, due: "2026-12-30", priority: "high" })),
    ["tasks", "add", "Write blog post", "--list", "1", "--due", "2026-12-30", "--priority", "high", "--json"]
);
assert.deepEqual(
    unbox(model.args("add", { title: "Simple task", listId: 0, due: "bad-date", priority: "none" })),
    ["tasks", "add", "Simple task", "--json"]
);
assert.deepEqual(unbox(model.args("add", { title: "   \n\t  " })), []);
assert.deepEqual(unbox(model.args("done", { id: 7 })), ["tasks", "done", "7", "--json"]);
assert.deepEqual(unbox(model.args("reopen", { id: 7 })), ["tasks", "reopen", "7", "--json"]);
assert.deepEqual(unbox(model.args("status", { id: 7, status: "in-process" })), ["tasks", "edit", "7", "--status", "in-process", "--json"]);
assert.deepEqual(unbox(model.args("status", { id: 7, status: "bogus" })), []);
assert.deepEqual(unbox(model.args("edit", { id: 7, due: "none" })), ["tasks", "edit", "7", "--due", "none", "--json"]);
assert.deepEqual(unbox(model.args("edit", { id: 7, priority: "medium" })), ["tasks", "edit", "7", "--priority", "medium", "--json"]);
assert.deepEqual(unbox(model.args("edit", { id: 7 })), []);
assert.deepEqual(unbox(model.args("done", { id: -1 })), []);
assert.deepEqual(unbox(model.args("done", { id: "7; touch /tmp/x" })), []);

// 6. Error mapping, refresh interval, and states
assert.equal(model.errorKey(127, {}), "notInstalled");
assert.equal(model.errorKey(2, {}), "invalidInput");
assert.equal(model.errorKey(3, {}), "noDatabase");
assert.equal(model.errorKey(5, { errorCode: "not_running" }), "notRunning");
assert.equal(model.errorKey(6, {}), "refused");
assert.equal(model.readErrorKey("noDatabase"), "noDatabase");
assert.equal(model.readErrorKey("notRunning"), "commandFailed");
assert.equal(model.readErrorKey("bogus"), "commandFailed");
assert.equal(model.writeErrorKey("notRunning"), "notRunning");
assert.equal(model.writeErrorKey("invalidInput"), "invalidInput");
assert.equal(model.writeErrorKey("noDatabase"), "commandFailed");
assert.equal(model.refreshIntervalMs(0), 0);
assert.equal(model.refreshIntervalMs(-5), 0);
assert.equal(model.refreshIntervalMs("5"), 0);
assert.equal(model.refreshIntervalMs(5), 300000);
assert.equal(model.refreshIntervalMs(999), 3600000);
assert.ok(model.msUntilNextMidnight(NOW) > 1000 && model.msUntilNextMidnight(NOW) <= 86405000);

// Timed task overdue calculation & local date alignment
const timedPast = unbox(model.parseTasks(JSON.stringify({
    ok: true,
    data: [{
        id: 42,
        summary: "Past morning reminder",
        due: "2026-12-25T08:00:00",
        dueMs: NOW - 3600000,
        dueAllDay: false,
        overdue: false,
        completed: false,
        status: "needs-action",
        listId: 1,
        list: "Personal"
    }]
}))).tasks[0];
assert.equal(model.dueKind(timedPast, NOW), "overdue");
assert.equal(unbox(model.summarize([timedPast], 0, NOW)).overdue, 1);

assert.equal(model.stateKey(false, "noDatabase", false, sum), "noDatabase");
assert.equal(model.stateKey(false, "notRunning", false, sum), "commandFailed");
assert.equal(model.stateKey(true, "", false, sum), "noLists");
assert.equal(model.stateKey(true, "", true, sum), "overdue");
assert.equal(model.stateKey(true, "", true, { open: 3, overdue: 0 }), "open");
assert.equal(model.stateKey(true, "", true, { open: 0, overdue: 0 }), "clear");

// 7. Adversarial / markup / bidi / bounds regression coverage
const hostile = [
    '<img src="https://example.invalid/tracker">',
    "<b>Bold</b> & <script>alert(1)</script>",
    "\u202e<a href='file:///etc/passwd'>click</a>",
    "line1\0\x07\x1b[31m\u2066\u200fline2",
    "x".repeat(2000),
    null,
    undefined,
    12345,
    {},
    []
];

for (const payload of hostile) {
    const tip = model.tooltip("OmaCal Tasks", payload, payload);
    assert.ok(tip.length <= 180);
    assert.ok(!/[<>&\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/.test(tip));

    const single = model.cleanSingleLine(payload);
    assert.ok(single.length <= 240);
    assert.ok(!/[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/.test(single));

    const multi = model.cleanMultiLine(payload);
    assert.ok(multi.length <= 1000);
    assert.ok(!/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/.test(multi));
}

// Payload size limit (4 MiB) & collection size limit (500)
assert.equal(model.parseTasks("x".repeat(4200000)).ok, false);
const hugeList = Array.from({ length: 650 }, (_, i) => ({
    id: i + 1,
    summary: `Task ${i + 1}`,
    status: "needs-action",
    completed: false,
    listId: 1,
    list: "Calendar"
}));
const capped = unbox(model.parseTasks(JSON.stringify({ ok: true, data: hugeList })));
assert.equal(capped.ok, true);
assert.equal(capped.tasks.length, 500);

console.log("Model unit & adversarial tests passed.");
