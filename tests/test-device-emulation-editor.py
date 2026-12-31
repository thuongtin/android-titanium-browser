"""Run with Python 3 and a JDK 17+. No Chromium checkout or Android device needed."""
from hashlib import md5
from pathlib import Path
import os
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "patches/0050-device-emulation-editor.patch"
PATCH = ROOT / "patches/0054-device-preset-cards.patch"


def rebuild(work):
    # Reconstruct the UI and PR6 preset model. The storage API is faked below.
    chunks = []
    for patch in sorted((ROOT / "patches").glob("*.patch")):
        if patch.name > "0055-inline-device-selection.patch":
            continue
        for chunk in patch.read_text(encoding="utf8").split("diff --git ")[1:]:
            name = Path(chunk.split()[0]).name
            if name in ("BrowserProfilePresetPicker.java", "BrowserProfileFingerprintDialog.java", "BrowserProfileManagerSheet.java",
                        "browser_profile_fingerprint_dialog.xml",
                        "browser_profile_fingerprint_preview_row.xml",
                        "browser_profile_fingerprint_option.xml") or (
                    name == "BrowserProfileFingerprintConfig.java" and patch.name.startswith("0023")):
                chunks.append("diff --git " + chunk)
    subprocess.run(["git", "init", "-q"], cwd=work, check=True)
    subprocess.run(["git", "apply", "--whitespace=error", "-"], cwd=work,
                   input="".join(chunks).encode(), check=True)


def check_resources(work, editor, sheet):
    patch = BASE.read_text(encoding="utf8") + PATCH.read_text(encoding="utf8")
    adds = "\n".join(line[1:] for line in patch.splitlines() if line.startswith("+"))
    messages = re.findall(r'<message name="IDS_EMULATION_(\w+)"[^>]*>\s*(.*?)\s*</message>', adds)
    vi = dict(re.findall(r'<translation id="(\d+)">([^<]+)</translation>', adds))
    # These three translations already exist in the base Chromium XTB.
    reused = {"Expanded", "Collapsed", "Advanced"}
    assert len(messages) == len(vi) + len(reused) >= 20
    keys = set()
    for name, english in messages:
        ident = int(md5(english.encode()).hexdigest()[:16], 16) & ((1 << 63) - 1)
        if english not in reused:
            assert vi[str(ident)].strip() and vi[str(ident)] != english
        keys.add("emulation_" + name.lower())
    attr = "{http://schemas.android.com/apk/res/android}"
    ids = set()
    picker = next(work.rglob("BrowserProfilePresetPicker.java")).read_text(encoding="utf8")
    sources = editor + sheet + picker
    for xml in work.rglob("*.xml"):
        sources += xml.read_text(encoding="utf8")
        for node in ET.parse(xml).iter():
            ids.add(node.get(attr + "id", "").split("/")[-1])
            if node.tag in ("Button", "TextView"):
                assert node.get(attr + "layout_height") in (None, "wrap_content")
                assert node.get(attr + "singleLine") != "true"
    used = set(re.findall(r'(?:R.string\.|@string/)(emulation_\w+)', sources))
    assert used <= keys
    assert keys - used == {"emulation_hint", "emulation_off", "emulation_hide", "emulation_turn_off",
                           "emulation_question", "emulation_renew", "emulation_renew_hint",
                           "emulation_idle", "emulation_draft", "emulation_new_seed"}
    assert set(re.findall(r'R.id.(fp_\w+)', editor + picker)) <= ids
    assert "BrowserProfileUi.columns" not in editor and "selected == 0 || selected == 2" in sheet
    assert "setScreenReaderFocusable(card, true)" in picker and "node.setChecked" in picker
    assert "onPick.accept(id)" in picker and "saveBrowserProfileFingerprint" not in picker
    assert "new BrowserProfilePresetPicker(presetGroup, this::pick)" in editor
    assert "ViewCompat.setStateDescription" in editor and "ic_expand_more_black_24dp" in editor
    assert "config.screenWidthDp >= 600" in picker and "config.fontScale" in picker
    assert "preset.shortTag" not in picker + editor and "preset.screenWidth" not in picker
    assert "BrowserProfilePresetPicker.localeLabel(context, preset)" in editor
    assert "emulation_real" in editor and "emulation_vary_hint" in editor
    assert "cancelPrompt(page)" in sheet and "restoreFocus(page)" in sheet
    assert editor.count("saveBrowserProfileFingerprint(") == 1
    assert "if (!expected.editable)" in editor and "state.restore();" in editor
    cancel = editor.split("cancel.setOnClickListener", 1)[1].split("accept.setOnClickListener")[0]
    assert "focus(source)" in cancel and "save(" not in cancel
    assert editor.count("save(true)") == 1 and "actions.confirm(clearButton, true)" in editor


def run_jvm(work, editor):
    # Exercise the actual draft and save methods against a controllable 0048 result.
    config = next(work.rglob("BrowserProfileFingerprintConfig.java"))
    (work / config.name).write_text(config.read_text(encoding="utf8").split("package ", 1)[1]
                                   .split(";", 1)[1], encoding="utf8")
    draft = editor[editor.index("    private static boolean same"):editor.index("    private static void focus")]
    save = editor[editor.index("            void save(boolean"):editor.index("            void confirm(")]
    harness = """
import java.util.List;
class BrowserProfileFingerprintDialog {
""" + draft + """
    enum SaveResult { SAVED, WRITE_FAILED, CONFLICT, UNSUPPORTED }
    static class View {
        boolean enabled = true, checked;
        int text;
        void setEnabled(boolean value) { enabled = value; }
        boolean isEnabled() { return enabled; }
        boolean isChecked() { return checked; }
        void setTextColor(int value) {}
        void setText(int value) { text = value; }
    }
    static class R { static class attr { static int colorError; } static class string {
        static int emulation_error = 1, emulation_conflict = 2, emulation_unsupported = 3;
    }}
    static Object expected = new Object();
    static class info { static String dirName = "A"; }
    static class page { static View save = new View(); }
    static class ProfileManager {
        static SaveResult result;
        static BrowserProfileFingerprintConfig written;
        static int calls;
        static SaveResult saveBrowserProfileFingerprint(String dir, Object token,
                                                        BrowserProfileFingerprintConfig config) {
            assert dir.equals("A") && token == expected;
            calls++;
            written = config;
            return result;
        }
    }
    static final Listener onSaved = new Listener();
    static class Listener {
        int calls;
        boolean reset;
        void onSaved(BrowserProfileFingerprintConfig config, boolean clear) {
            calls++;
            reset = clear;
        }
    }
    static void focus(View view) { assert view == status; }
    static View enableSwitch = new View(), status = new View(), clearButton = new View();
    static View details = new View(), advanced = new View(), regenerateButton = new View();
    static class editor {
        static void refresh() {}
        static class picker {
            static void disable() { optionViews.forEach(v -> v.setEnabled(false)); }
        }
    }
    static class MaterialColors { static int getColor(View v, int attr) { return attr; } }
    static List<View> optionViews = List.of(new View());
    static Draft state;
    static class Actions {
""" + save + """
    }
    public static void main(String[] args) {
        var presets = BrowserProfileFingerprintConfig.getPresets();
        var defaults = BrowserProfileFingerprintConfig.disabled();
        assert presets.size() == 6 && !defaults.enabled && defaults.seedHex.isEmpty();
        var action = new Actions();
        for (var preset : presets) {
            var original = new BrowserProfileFingerprintConfig(true, preset.id, "a".repeat(64));
            state = new Draft(original);
            state.presetId = presets.get(1).id;
            state.seedHex = "b".repeat(64);
            var off = state.candidate(false);
            assert !off.enabled && off.presetId.equals(original.presetId);
            assert off.seedHex.equals(original.seedHex);
            state.restore();
            assert same(original, state.candidate(true));
            assert same(off, new Draft(off).candidate(false));
        }
        state = new Draft(defaults);
        enableSwitch.checked = true;
        state.presetId = presets.get(2).id;
        ProfileManager.result = SaveResult.WRITE_FAILED;
        action.save(false);
        var failed = ProfileManager.written;
        assert failed.enabled && failed.seedHex.length() == 64;
        assert status.text == 1 && page.save.enabled && onSaved.calls == 0;
        ProfileManager.result = SaveResult.SAVED;
        action.save(false);
        assert same(failed, ProfileManager.written) && onSaved.calls == 1 && !onSaved.reset;
        state = new Draft(failed);
        ProfileManager.result = SaveResult.WRITE_FAILED;
        action.save(true);
        assert same(failed, state.candidate(true)) && onSaved.calls == 1;
        ProfileManager.result = SaveResult.SAVED;
        action.save(true);
        assert ProfileManager.written == null && onSaved.calls == 2 && onSaved.reset;
        for (var result : List.of(SaveResult.CONFLICT, SaveResult.UNSUPPORTED)) {
            page.save.enabled = clearButton.enabled = true;
            ProfileManager.result = result;
            action.save(false);
            assert status.text == (result == SaveResult.CONFLICT ? 2 : 3);
            assert !page.save.enabled && !clearButton.enabled && !optionViews.get(0).enabled;
            assert same(failed, state.candidate(true)) && onSaved.calls == 2;
            int calls = ProfileManager.calls;
            action.save(true);
            action.save(false);
            assert ProfileManager.calls == calls;
        }
    }
}
"""
    (work / "EditorTest.java").write_text(harness, encoding="utf8")
    java = os.environ.get("JAVA", "java")
    compiler = ([java, "-jar", os.environ["ECJ_JAR"], "-17", "-proc:none"]
                if "ECJ_JAR" in os.environ else [os.environ.get("JAVAC", "javac")])
    subprocess.run(compiler + ["-encoding", "UTF-8", config.name, "EditorTest.java"],
                   cwd=work, check=True)
    subprocess.run([java, "-ea", "BrowserProfileFingerprintDialog"], cwd=work, check=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        rebuild(work)
        editor = next(work.rglob("BrowserProfileFingerprintDialog.java")).read_text(encoding="utf8")
        sheet = next(work.rglob("BrowserProfileManagerSheet.java")).read_text(encoding="utf8")
        check_resources(work, editor, sheet)
        run_jvm(work, editor)
        print("PASS: 0055 patch replay, VI/EN resources, editor guards and JVM draft/save cases")
