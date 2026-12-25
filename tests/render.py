#!/usr/bin/python3
"""Render TasksCard.qml offscreen across states, themes, and locales with fake demo data."""

import argparse
import json
import os
import pathlib
import subprocess
import sys
import tempfile

args = argparse.ArgumentParser(description=__doc__)
args.add_argument("--theme", choices=["tokyo-night", "flexoki-light"], default="tokyo-night")
args.add_argument("--compact", action="store_true")
args.add_argument("languages", nargs="*")
options = args.parse_args()

p = pathlib.Path
base = p(__file__).resolve().parents[1]
out = base / "preview"
out.mkdir(exist_ok=True)

# Fixed UTC timestamp: 2026-12-25 10:00:00 UTC (never leaks user timeline).
DEMO_NOW_MS = 1798192800000

DEMO_LISTS = [
    {"id": 1, "name": "Personal", "color": "#4f9cf9", "onThisDevice": False, "open": 4},
    {"id": 2, "name": "Work", "color": "#f59e0b", "onThisDevice": False, "open": 2},
]

DEMO_TASKS = [
    {
        "id": 101,
        "summary": "Renew domain before DNS cutover",
        "notes": "Confirm auto-renew and CAA records on registrar.",
        "due": "2026-12-23",
        "dueMs": 1797984000000,
        "dueAllDay": True,
        "overdue": True,
        "completed": False,
        "status": "needs-action",
        "priority": 1,
        "list": "Work",
        "listId": 2,
        "canWrite": True,
    },
    {
        "id": 102,
        "summary": "Draft v1.0 release notes and changelog",
        "notes": "Highlight keyboard shortcuts, multi-list filtering, and theme support.",
        "due": "2026-12-25",
        "dueMs": 1798156800000,
        "dueAllDay": True,
        "overdue": False,
        "completed": False,
        "status": "in-process",
        "priority": 5,
        "list": "Personal",
        "listId": 1,
        "canWrite": True,
    },
    {
        "id": 103,
        "summary": "Review CalDAV VTODO sync edge cases",
        "notes": "",
        "due": "2026-12-26",
        "dueMs": 1798243200000,
        "dueAllDay": True,
        "overdue": False,
        "completed": False,
        "status": "needs-action",
        "priority": 9,
        "list": "Work",
        "listId": 2,
        "canWrite": True,
    },
    {
        "id": 104,
        "summary": "Pick up coffee beans & oat milk",
        "notes": "",
        "due": None,
        "dueMs": None,
        "dueAllDay": False,
        "overdue": False,
        "completed": False,
        "status": "needs-action",
        "priority": 0,
        "list": "Personal",
        "listId": 1,
        "canWrite": True,
    },
    {
        "id": 105,
        "summary": "Prepare weekly project status update",
        "notes": "Summarized completed milestones and upcoming deliverables.",
        "due": "2026-12-24",
        "dueMs": 1798070400000,
        "dueAllDay": True,
        "overdue": False,
        "completed": True,
        "status": "completed",
        "priority": 0,
        "list": "Personal",
        "listId": 1,
        "canWrite": True,
    },
]

SAMPLES = [
    {
        "name": "overview",
        "available": True,
        "readError": "",
        "writeError": "",
        "lists": DEMO_LISTS,
        "tasks": DEMO_TASKS,
        "showDone": False,
        "adding": False,
        "expandedId": -1,
    },
    {
        "name": "expanded",
        "available": True,
        "readError": "",
        "writeError": "",
        "lists": DEMO_LISTS,
        "tasks": DEMO_TASKS,
        "showDone": True,
        "adding": False,
        "expandedId": 102,
    },
    {
        "name": "adding",
        "available": True,
        "readError": "",
        "writeError": "",
        "lists": DEMO_LISTS,
        "tasks": DEMO_TASKS,
        "showDone": False,
        "adding": True,
        "expandedId": -1,
    },
    {
        "name": "not-running",
        "available": True,
        "readError": "",
        "writeError": "notRunning",
        "lists": DEMO_LISTS,
        "tasks": DEMO_TASKS,
        "showDone": False,
        "adding": False,
        "expandedId": -1,
    },
    {
        "name": "clear",
        "available": True,
        "readError": "",
        "writeError": "",
        "lists": DEMO_LISTS,
        "tasks": [DEMO_TASKS[4]],
        "showDone": False,
        "adding": False,
        "expandedId": -1,
    },
    {
        "name": "no-database",
        "available": False,
        "readError": "noDatabase",
        "writeError": "",
        "lists": [],
        "tasks": [],
        "showDone": False,
        "adding": False,
        "expandedId": -1,
    },
]

suffix = ("-light" if options.theme == "flexoki-light" else "") + ("-compact" if options.compact else "")

for lang in options.languages or ["en"]:
    if lang not in ("en", "zh-CN", "ja"):
        raise ValueError(f"Unsupported preview language: {lang}")

    with tempfile.TemporaryDirectory() as scratch:
        theme = p(scratch) / ".local/state/omarchy/current/theme"
        theme.parent.mkdir(parents=True)
        palette = p("/usr/share/omarchy/themes") / options.theme
        if not (palette / "colors.toml").exists():
            raise SystemExit("Missing theme " + options.theme)
        theme.symlink_to(palette)

        cfg = p(scratch) / "qs"
        cfg.mkdir()
        for item in p("/usr/share/omarchy/shell").iterdir():
            if item.name != "shell.qml":
                (cfg / item.name).symlink_to(item)
        (cfg / "lang").write_text(lang)

        qml = (
            r"""
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "@PLUGIN@/Model.js" as Model

ShellRoot {
    id: host
    property var samples: @DATA@
    property var card
    property int i: 0
    property var events: []

    function exercise() {
        var v = host.card
        var sample = host.samples[0]
        v.lists = Model.parseLists(JSON.stringify({ ok: true, data: sample.lists })).lists
        v.tasks = Model.parseTasks(JSON.stringify({ ok: true, data: sample.tasks })).tasks
        v.available = true
        v.readError = ""
        v.writeError = ""
        v.showDone = false
        v.adding = false
        v.nowMs = @NOW@

        v.toggleTaskRequested.connect(function(id, open) { host.events.push("toggle:" + id + ":" + open) })
        v.refreshRequested.connect(function() { host.events.push("refresh") })
        v.addTaskRequested.connect(function(title, listId, due, priority) {
            host.events.push("add:" + title + ":" + listId + ":" + due + ":" + priority)
        })

        v.resetNavigation()
        v.moveCursor(0, 1)
        if (v.cursor !== 0) { console.log("LOADERROR cursor move down"); return }
        v.activateCursor()
        v.shortcut("e")
        if (v.expandedId !== 101) { console.log("LOADERROR expand shortcut", v.expandedId); return }
        if (!v.goBack() || v.expandedId !== -1) { console.log("LOADERROR goBack expand"); return }
        v.shortcut("d")
        if (!v.showDone) { console.log("LOADERROR showDone shortcut"); return }
        v.shortcut("d")
        v.shortcut("r")
        v.openAdd()
        if (!v.adding) { console.log("LOADERROR openAdd"); return }
        v.draftTitle = "Ship GitHub release"
        v.draftDueChoice = "tomorrow"
        v.draftPriority = "high"
        v.submitAdd()
        if (!v.goBack() || v.adding) { console.log("LOADERROR goBack add"); return }

        var expected = ["toggle:101:true", "refresh", "add:Ship GitHub release:1:2026-12-26:high"]
        if (JSON.stringify(host.events) !== JSON.stringify(expected)) {
            console.log("LOADERROR events mismatch", JSON.stringify(host.events))
            return
        }
        v.finishAdd()
        console.log("Checked panel keyboard & action flows")
    }

    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 560
        implicitHeight: 960
        color: Commons.Color.popups.background

        Rectangle {
            id: frame
            width: Style.space(@WIDTH@)
            height: (host.card ? host.card.implicitHeight : 80) + 2 * Style.spacing.popupPadding + 4
            radius: Math.max(Style.space(6), Style.cornerRadius)
            color: Commons.Color.popups.background
            border.color: Commons.Color.popups.border
            border.width: 2
            anchors.centerIn: parent
        }
    }

    Timer {
        id: begin
        interval: 160
        running: true
        repeat: false
        onTriggered: {
            if (!host.card) {
                var component = Qt.createComponent("@PLUGIN@/TasksCard.qml")
                if (component.status !== Component.Ready) {
                    console.log("LOADERROR " + component.errorString())
                    Qt.quit()
                    return
                }
                var pad = Style.spacing.popupPadding + 2
                host.card = component.createObject(frame, { x: pad, y: pad, width: frame.width - 2 * pad })
                if (!host.card) {
                    console.log("LOADERROR cannot create TasksCard")
                    Qt.quit()
                    return
                }
                host.exercise()
            }
            var row = host.samples[host.i]
            host.card.available = row.available
            host.card.readError = row.readError
            host.card.writeError = row.writeError
            host.card.lists = Model.parseLists(JSON.stringify({ ok: true, data: row.lists })).lists
            host.card.tasks = Model.parseTasks(JSON.stringify({ ok: true, data: row.tasks })).tasks
            host.card.nowMs = @NOW@
            host.card.showDone = row.showDone
            host.card.adding = row.adding
            host.card.draftTitle = row.adding ? "Publish omacal-tasks on GitHub" : ""
            host.card.draftDueChoice = row.adding ? "tomorrow" : "none"
            host.card.draftPriority = row.adding ? "high" : "none"
            host.card.expandedId = row.expandedId
            host.card.cursor = row.expandedId >= 0 ? 1 : -1
            grab.start()
        }
    }

    Timer {
        id: grab
        interval: 240
        repeat: false
        onTriggered: {
            if (frame.height < 100 || frame.height > 940) {
                console.log("LOADERROR frame height out of bounds", frame.height, host.samples[host.i].name)
            }
            frame.grabToImage(function(result) {
                var f = "@OUT@/" + host.samples[host.i].name + "-@LANG@.png"
                console.log("render", f, frame.width, frame.height, result.saveToFile(f))
                if (++host.i === host.samples.length)
                    Qt.quit()
                else
                    begin.restart()
            })
        }
    }
}
"""
            .replace("@PLUGIN@", base.as_uri())
            .replace("@OUT@", str(out))
            .replace("@DATA@", json.dumps(SAMPLES))
            .replace("@LANG@", lang + suffix)
            .replace("@NOW@", str(DEMO_NOW_MS))
            .replace("@WIDTH@", "350" if options.compact else "410")
        )
        (cfg / "shell.qml").write_text(qml)

        env = dict(
            os.environ,
            HOME=scratch,
            TZ="UTC",
            XDG_STATE_HOME=str(p(scratch) / ".local/state"),
            XDG_CONFIG_HOME=str(p(scratch) / ".config"),
            XDG_CACHE_HOME=str(p(scratch) / ".cache"),
            XDG_RUNTIME_DIR=scratch,
            QT_QPA_PLATFORM="offscreen",
            QT_STYLE_OVERRIDE="",
            QT_QPA_PLATFORMTHEME="",
            QT_QUICK_BACKEND="software",
            OMARCHY_LANGUAGE_FILE=str(cfg / "lang"),
        )
        run = subprocess.run(
            ["quickshell", "-p", str(cfg), "--no-color"],
            env=env,
            capture_output=True,
            text=True,
            timeout=40,
        )
        log = run.stdout + run.stderr
        print(
            "\n".join(
                ln
                for ln in log.splitlines()
                if "TasksCard" in ln or "qml:" in ln or "ERROR" in ln or "WARN file:" in ln
            )[:3000]
        )
        bad_markers = [
            "LOADERROR",
            "TypeError",
            "ReferenceError",
            "Binding loop",
            "Cannot assign",
            "Unable to assign",
        ]
        if (
            run.returncode
            or any(m in log for m in bad_markers)
            or log.count("render ") != len(SAMPLES)
            or "Checked panel keyboard & action flows" not in log
            or " false\n" in log
            or any(not (out / f"{s['name']}-{lang}{suffix}.png").is_file() for s in SAMPLES)
        ):
            print("FAILED RENDER LOG:\n" + log[-2000:], file=sys.stderr)
            sys.exit(1)

print("All offscreen renders and interactive panel checks passed.")
