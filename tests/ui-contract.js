/* Cross-check manifest, QML safety sinks, i18n completeness, and process boundaries. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.resolve(__dirname, "..");
const read = (file) => fs.readFileSync(path.join(root, file), "utf8");

const manifest = JSON.parse(read("manifest.json"));
const panel = read(manifest.entryPoints.barWidget);
const card = read("TasksCard.qml");

// 1. Manifest checks
assert.equal(manifest.schemaVersion, 1);
assert.equal(manifest.id, "xudong.omacal-tasks");
assert.ok(!manifest.id.startsWith("omarchy."));
assert.equal(manifest.barWidget.allowMultiple, false);
assert.match(manifest.version, /^\d+\.\d+\.\d+$/);
assert.ok(manifest.kinds.includes("bar-widget"));
assert.ok(fs.existsSync(path.join(root, manifest.entryPoints.barWidget)));

// 2. Entry point contract
assert.ok(panel.includes('moduleName: "' + manifest.id + '"'));
assert.ok(panel.includes('ipcTarget: "' + manifest.id + '"'));
assert.ok(panel.includes('pluginVersion: "' + manifest.version + '"'));

// 3. No shell command interpolation or dynamic QML evaluation anywhere
assert.ok(!/sh\s+-c|bash\s+-c|\.run\(|eval\(|createQmlObject/.test(panel + card));

// 4. TasksCard.qml stays purely visual (no Process/FileView/execDetached)
assert.ok(!/Process\s*\{|FileView\s*\{|execDetached/.test(card));

// 5. All Text elements in TasksCard.qml go through PlainText (Text.PlainText)
const bareTextMatches = card.match(/(?<!component PlainText:\s)(?<!Plain)Text\s*\{/g) || [];
assert.equal(bareTextMatches.length, 0, "Found bare Text element in TasksCard.qml");
assert.match(card, /component PlainText:\s*Text\s*\{\s*textFormat:\s*Text\.PlainText/);

// 6. All tooltipText sinks go through Model.tooltip()
const tooltipLines = panel.match(/tooltipText:[^\n]+/g) || [];
assert.equal(tooltipLines.length, 1);
assert.match(tooltipLines[0], /Model\.tooltip\(/);

// 7. i18n catalog parity, coverage, & safety
const en = JSON.parse(read("i18n/en.json"));
const enKeys = Object.keys(en).sort();
for (const lang of ["en", "zh-CN", "ja"]) {
    const cat = JSON.parse(read(`i18n/${lang}.json`));
    assert.deepEqual(Object.keys(cat).sort(), enKeys, `Key mismatch in i18n/${lang}.json`);
    for (const [key, val] of Object.entries(cat)) {
        const forms = typeof val === "string" ? [val] : Object.values(val);
        assert.ok(forms.length > 0, `Empty plural object ${lang}:${key}`);
        for (const form of forms) {
            assert.equal(typeof form, "string");
            assert.ok(form.length > 0, `Empty string ${lang}:${key}`);
            assert.ok(!/[<>\u0000]/.test(form), `Unsafe char in ${lang}:${key}`);
        }
    }
}

// Every literal tr.t/tr.tn key and every dynamic read/write/priority key must exist, with zero dead keys.
const combinedQml = panel + "\n" + card;
const referenced = new Set();
for (const m of combinedQml.matchAll(/tr\.tn?\(\s*"([^"]+)"\s*[,)]/g)) {
    referenced.add(m[1]);
}
for (const k of ["notInstalled", "noDatabase", "invalidOutput", "commandFailed"]) {
    referenced.add(`status.${k}`);
    referenced.add(`error.${k}.title`);
    referenced.add(`error.${k}.body`);
}
for (const k of ["notRunning", "refused", "invalidInput", "notInstalled", "commandFailed"]) {
    referenced.add(`banner.${k}`);
}
for (const k of ["none", "low", "medium", "high"]) {
    referenced.add(`priority.${k}`);
}
const missingKeys = [...referenced].filter((k) => !(k in en)).sort();
const unusedKeys = enKeys.filter((k) => !referenced.has(k));
assert.deepEqual(missingKeys, [], `Missing i18n keys: ${missingKeys.join(", ")}`);
assert.deepEqual(unusedKeys, [], `Unused i18n keys: ${unusedKeys.join(", ")}`);

console.log("UI contract, safety sinks, and i18n parity tests passed.");
