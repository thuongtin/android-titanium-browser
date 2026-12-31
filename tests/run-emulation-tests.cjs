// Offline reference models and source checks. No Android runtime or profile data.
// Run with node --test tests/run-emulation-tests.cjs
const assert = require('node:assert/strict');
const {test} = require('node:test');
const {execFileSync} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

// Dimensions and IME inset are in unzoomed CSS pixels. The document is
// scrollable, and the focused input must fit inside the visual viewport.
const draft = {value: 'Hẹn 09:30', selection: [4, 9], focus: 'appointment'};
const portrait = {width: 390, height: 844, ime: 0, zoom: 1};
function layout(previous, frame) {
    const {width, height, ime, zoom} = frame;
    const top = width < 600 ? 700 : 430; // form wraps into one column
    const bottom = top + 44;
    const visible = (height - ime) / zoom;
    const scroll = Math.min(top, Math.max(previous.scroll, bottom - visible));
    return {...previous, top, bottom, visible, scroll};
}

function checkForm(state, expectedHeight) {
    assert.deepEqual(state.draft, draft);
    assert.equal(state.visible, expectedHeight);
    assert.ok(state.scroll <= state.top && state.scroll + state.visible >= state.bottom,
        'input clipped');
}

test('model: rotate with IME open, zoom, dismiss IME and restore portrait', () => {
    let state = {draft: structuredClone(draft), scroll: 0};
    const landscape = {width: 844, height: 390, ime: 190, zoom: 1};
    for (const [frame, height] of [
        [portrait, 844], [{...portrait, ime: 320}, 524],
        [landscape, 200], [{...landscape, zoom: 2}, 100],
        [{...landscape, ime: 0, zoom: 2}, 195], [portrait, 844],
    ]) {
        state = layout(state, frame);
        checkForm(state, height);
    }
    // Negative controls for ignoring the IME, losing selection and stale zoom.
    const zoomed = layout(state, {...landscape, zoom: 2});
    assert.throws(() => checkForm({...zoomed, scroll: 0}, 100), /input clipped/);
    assert.throws(() => checkForm({...zoomed, draft: {...draft, selection: [0, 0]}}, 100),
        assert.AssertionError);
    assert.throws(() => checkForm(zoomed, 200), assert.AssertionError);
});

function local(instant, timeZone) {
    const fmt = new Intl.DateTimeFormat('en-GB', {
        timeZone, year: 'numeric', month: '2-digit', day: '2-digit',
        hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZoneName: 'longOffset',
    });
    const p = Object.fromEntries(fmt.formatToParts(instant).map(x => [x.type, x.value]));
    return `${p.year}-${p.month}-${p.day} ${p.hour}:${p.minute} ${p.timeZoneName}`;
}

const ny = 'America/New_York';
const vn = 'Asia/Ho_Chi_Minh';
test('model + host Intl: one appointment, date rollover and disabled mode', () => {
    const instant = Date.parse('2025-07-01T02:30Z');
    const display = (enabled, selected) => local(instant, enabled ? selected : vn);
    const baseline = local(instant, vn);
    assert.equal(baseline, '2025-07-01 09:30 GMT+07:00');
    assert.equal(display(true, ny), '2025-06-30 22:30 GMT-04:00');
    assert.notEqual(display(true, ny), baseline);
    assert.equal(display(false, ny), baseline);
    assert.equal(display(false, 'invalid/unused'), baseline);
    assert.equal(display(true, vn), baseline);
});

test('host Intl: spring gap and autumn fold with a non-DST control', () => {
    for (const [utc, expected, control] of [
        ['03-09T06:59', '01:59 GMT-05:00', '13:59'],
        ['03-09T07:00', '03:00 GMT-04:00', '14:00'],
        ['11-02T05:30', '01:30 GMT-04:00', '12:30'],
        ['11-02T06:30', '01:30 GMT-05:00', '13:30'],
    ]) {
        const instant = Date.parse(`2025-${utc}Z`);
        const date = '2025-' + utc.slice(0, 5);
        assert.equal(local(instant, ny), date + ' ' + expected);
        assert.equal(local(instant, vn), date + ' ' + control + ' GMT+07:00');
    }
});

// Replay only the UI files created by the series. Later patches, including
// removals, must take effect before we check a guard.
function readUi() {
    const dir = path.resolve(__dirname, '../patches');
    const prefix = 'chrome/android/java/src/org/chromium/chrome/browser/profiles/';
    const names = ['BrowserProfileUi', 'BrowserProfileManagerSheet',
        'BrowserProfileFingerprintDialog', 'BrowserProfileEditorDialog', 'BrowserProfilePresetPicker',
        'BrowserProfileDevicePanel', 'BrowserProfileDeviceSearch', 'BrowserProfileDeviceFields'];
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'titanium-ui-'));
    try {
        const git = (...args) => execFileSync('git', args, {cwd: tmp});
        git('init', '-q');
        const includes = names.map(name => '--include=' + prefix + name + '.java');
        const patches = fs.readdirSync(dir).filter(f => f.endsWith('.patch')).sort()
            .map(file => path.join(dir, file))
            .filter(file => {
                const text = fs.readFileSync(file, 'utf8');
                return names.some(name => text.includes(' b/' + prefix + name + '.java'));
            });
        assert.ok(patches.length > 0);
        git('apply', '--whitespace=nowarn', ...includes, ...patches);
        return names.map(name => fs.readFileSync(path.join(tmp, prefix + name + '.java'), 'utf8'));
    } finally {
        fs.rmSync(tmp, {recursive: true, force: true});
    }
}

// Direct arguments only. This is a regression tripwire, not data-flow analysis.
function checkPrivacy(source) {
    const sinks = /\b(?:setText|setContentDescription|setHint|setTitle|Toast\.makeText|Log\.\w+|System\.(?:out|err)\.print\w*)\s*\([^;]*;/g;
    for (const [call] of source.matchAll(sinks)) {
        assert.doesNotMatch(call, /\b(?:seedHex|initialSeed|password|passwd|secret|uuid)\b/i);
    }
}

test('source: disabled summary returns before preset lookup, UI protects seed', () => {
    const sources = readUi();
    const [ui, sheet, dialog] = sources;
    assert.match(ui, /static String fingerprintSummary\([^)]*\)\s*\{\s*if\s*\(!config\.enabled\)\s*return context\.getString\(R\.string\.browser_profile_chip_fp_off\);/);
    assert.match(sheet, /BrowserProfileUi\.fingerprintSummary\(/);
    assert.match(dialog, /emulation_vary_confirm/);
    for (const source of sources) checkPrivacy(source);
});

test('controls: reject direct leaks across lines, allow static help text', () => {
    checkPrivacy('item.setText(R.string.browser_profile_fp_seed_help);');
    for (const bad of ['item.setText(state.seedHex);',
        'item.setContentDescription(\n  context.getString(id, initialSeed));',
        'Log.d(TAG,\n "value=" + current.seedHex);', 'Toast.makeText(c, password, 0);']) {
        assert.throws(() => checkPrivacy(bad), assert.AssertionError);
    }
});
