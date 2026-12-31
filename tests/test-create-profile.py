"""Check 0052 with Python 3 and JDK 17+, without an Android checkout."""

from hashlib import md5
from pathlib import Path
import re
import subprocess
import tempfile


PATCH = Path(__file__).resolve().parents[1] / "patches/0052-create-profile-device.patch"
diff = PATCH.read_text(encoding="utf8")
parts = {chunk.split()[0].split("/")[-1]: chunk for chunk in diff.split("diff --git ")[1:]}


def revised(name):
    return "\n".join(line[1:] for line in parts[name].splitlines() if line.startswith(("+", " ")))


def check_flow():
    core = revised("profile_manager.cc")
    assert core.index("while (entry != nullptr)") < core.index("!std::move(prepare).Run(new_path)")
    assert re.search(r"!std::move\(prepare\).Run\(new_path\)\) \{\s*"
                     r"std::move\(initialized_callback\).Run\(nullptr\);\s*return;\s*\}"
                     r"\s*// Add a storage entry", core)
    assert "Java_ProfileManager_prepareNewProfile(" in revised("profile_manager_android.cc")
    sheet = revised("BrowserProfileManagerSheet.java")
    assert "creation.retry.run()" in sheet and "deleteBrowserProfile(" not in sheet
    # Check the final form, including the shared inline picker introduced in 0055.
    with tempfile.TemporaryDirectory() as work:
        subprocess.run(["git", "init", "-q"], cwd=work, check=True)
        name = "chrome/android/java/src/org/chromium/chrome/browser/profiles/BrowserProfileEditorDialog.java"
        for patch in sorted(PATCH.parent.glob("*.patch")):
            text = patch.read_text(encoding="utf8")
            if " b/" + name in text:
                subprocess.run(["git", "apply", "--include=" + name, "-"],
                               cwd=work, input=text.encode(), check=True)
        editor = (Path(work) / name).read_text(encoding="utf8")
    assert "profile_create_custom" not in editor and "profile_create_apply" not in editor
    assert "picker.select(draft.enabled ? draft.presetId" in editor
    assert "BrowserProfileFingerprintDialog.setExpanded" in editor
    assert editor.index("if (creation.busy ||") < editor.index("creation.busy = !isEdit")
    assert editor.index("creation.busy = !isEdit") < editor.index("listener.onConfirmed(")
    assert "page.dirty && !creation.busy" in editor
    assert "if (busy) return;" in editor and "busy = false;" in editor
    assert "draft = BrowserProfileFingerprintConfig.disabled()" in editor
    assert "new BrowserProfilePresetPicker(choices, this::pick, true)" in editor
    messages = re.findall(r'<message name="IDS_PROFILE_CREATE_\w+"[^>]*>\s*(.*?)\s*</message>',
                          revised("android_chrome_strings.grd"))
    vi = dict(re.findall(r'<translation id="(\d+)">([^<]+)</translation>',
                         revised("android_chrome_strings_vi.xtb")))
    assert len(messages) >= 5
    for text in messages:
        ident = int(md5(text.encode()).hexdigest()[:16], 16) & ((1 << 63) - 1)
        assert vi[str(ident)].strip() and vi[str(ident)] != text


def check_preparation():
    # Compile the actual JNI preparation method. The store double simulates the
    # snapshot and compare-and-save boundary independently of profile creation.
    source = revised("ProfileManager.java")
    body = source[source.index("public static final class NewProfileSettings"):
                  source.index("public static void createBrowserProfile(")]
    body = re.sub(r'@Nullable |@CalledByNative|@JniType\("std::string"\) ', "", body)
    code = """
class Test {
    static class BrowserProfileFingerprintConfig {
        boolean enabled;
    }
    static class BrowserProfileFingerprintStore {
        enum SaveResult { SAVED, WRITE_FAILED, CONFLICT, UNSUPPORTED }
        static class Snapshot {
            boolean editable = true, hasSettings;
        }
        static Snapshot token = new Snapshot();
        static Snapshot snapshot(String dir) {
            assert dir.equals("New");
            return token;
        }
    }
    static int writes;
    static BrowserProfileFingerprintConfig config = new BrowserProfileFingerprintConfig();
    static BrowserProfileFingerprintStore.SaveResult result;
    static BrowserProfileFingerprintStore.SaveResult saveBrowserProfileFingerprint(
            String dir, BrowserProfileFingerprintStore.Snapshot expected,
            BrowserProfileFingerprintConfig draft) {
        assert expected == BrowserProfileFingerprintStore.token && draft == config;
        assert dir.equals("New");
        writes++;
        return result;
    }
    """ + body + """
    public static void main(String[] args) {
        assert prepareNewProfile(null, "New");
        assert prepareNewProfile(new NewProfileSettings(config), "New");
        config.enabled = true;
        BrowserProfileFingerprintStore.token.hasSettings = true;
        assert !prepareNewProfile(new NewProfileSettings(config), "New");
        BrowserProfileFingerprintStore.token.hasSettings = false;
        BrowserProfileFingerprintStore.token.editable = false;
        assert !prepareNewProfile(new NewProfileSettings(config), "New");
        assert writes == 0;
        BrowserProfileFingerprintStore.token.editable = true;
        for (var failure : BrowserProfileFingerprintStore.SaveResult.values()) {
            if (failure == BrowserProfileFingerprintStore.SaveResult.SAVED) continue;
            result = failure;
            var attempt = new NewProfileSettings(config);
            assert !prepareNewProfile(attempt, "New");
            assert attempt.failure == failure;
        }
        result = BrowserProfileFingerprintStore.SaveResult.SAVED;
        var retry = new NewProfileSettings(config);
        assert prepareNewProfile(retry, "New") && retry.failure == null;
        assert writes == 4;
    }
}
"""
    with tempfile.TemporaryDirectory() as work:
        Path(work, "Test.java").write_text(code, encoding="utf8")
        subprocess.run(["javac", "Test.java"], cwd=work, check=True)
        subprocess.run(["java", "-ea", "Test"], cwd=work, check=True)


if __name__ == "__main__":
    check_flow()
    check_preparation()
    print("0052 creation flow, translations and preparation checks passed")
