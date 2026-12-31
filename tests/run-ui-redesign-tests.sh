#!/bin/bash
# Gate for the browser profile UI redesign (patches 0025+): rebuilds the series-owned UI sources
# from the patch files, asserts that security and fail-closed guards survived the redesign, checks
# string/a11y invariants and runs the BrowserProfileUiFormat JVM tests.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JAVA_HOME="${JAVA_HOME:-/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home}"
JAVAC="$JAVA_HOME/bin/javac"
JAVA="$JAVA_HOME/bin/java"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "=== UI-1. Rebuild series-owned profile UI files and assert guards ==="
python3 - "$REPO_ROOT" "$TMP_DIR/work" <<'PY'
import glob, os, re, subprocess, sys
import xml.etree.ElementTree as ET

repo, work = sys.argv[1], sys.argv[2]
os.makedirs(work)
subprocess.run(["git", "-C", work, "init", "-q"], check=True)
patches = sorted(glob.glob(os.path.join(repo, "patches", "*.patch")))
assert len(patches) >= 35, f"expected >= 35 patches, found {len(patches)}"

PREFIXES = (
    "chrome/android/java/src/org/chromium/chrome/browser/profiles/",
    "chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles/",
    "chrome/android/java/res/layout/browser_profile_",
)

def split_diffs(text):
    parts = re.split(r"(?m)^(?=diff --git )", text)
    return [p for p in parts if p.startswith("diff --git ")]

def diff_path(chunk):
    return chunk.split("\n", 1)[0].split(" b/", 1)[1].strip()

# Keep only files that the series itself creates, so the reconstruction needs no upstream tree.
owned = {}
for p in patches:
    for chunk in split_diffs(open(p, encoding="utf-8").read()):
        path = diff_path(chunk)
        if path.startswith(PREFIXES) and path not in owned:
            owned[path] = "\nnew file mode " in chunk.split("\n@@", 1)[0]
owned = {k for k, v in owned.items() if v}
for p in patches:
    diff = "".join(c for c in split_diffs(open(p, encoding="utf-8").read()) if diff_path(c) in owned)
    if diff:
        r = subprocess.run(["git", "-C", work, "apply", "--whitespace=nowarn", "-"],
                           input=diff, text=True)
        assert r.returncode == 0, f"git apply failed for {os.path.basename(p)}"

def src(rel):
    return open(os.path.join(work, rel), encoding="utf-8").read()

J = "chrome/android/java/src/org/chromium/chrome/browser/profiles/"
L = "chrome/android/java/res/layout/"
checks = 0
def need(rel, token):
    global checks
    checks += 1
    assert token in src(rel), f"{rel}: missing guard token {token!r}"

proxy = J + "BrowserProfileProxyDialog.java"
for token in ("SingBoxCoreManager.isCoreAvailable()", "singBoxRadio.setVisibility(View.GONE)",
              "singBoxRadio.setEnabled(false)", "SingBoxCoreManager.validateSingleConfig(",
              "if (!candidate.isValid())", "BrowserProfileProxyConfig.isValidHost(",
              "BrowserProfileProxyConfig.parsePort(", "\"TitaniumProxyTest\""):
    need(proxy, token)
need(J + "BrowserProfileManagerSheet.java", "if (info.isDefault || info.isActive) return;")
need(J + "BrowserProfileManagerSheet.java", "item.setContentDescription(")
need(J + "BrowserProfileFingerprintDialog.java", "emulation_vary_confirm")
need(J + "BrowserProfileUi.java", "dialog.setCanceledOnTouchOutside(false);")
need(L + "browser_profile_proxy_dialog.xml", 'app:endIconMode="password_toggle"')
need(L + "browser_profile_proxy_dialog.xml", 'android:inputType="textPassword"')
need(L + "browser_profile_fingerprint_dialog.xml", 'android:scaleX="1"')

# One editor surface, accessible controls, and explicit diagnostics only.
sheet = J + "BrowserProfileManagerSheet.java"
for token in ("showBlocked(", "latest.isDefault", "latest.isActive", "holder.removeAllViews()",
              "TabStateDirectory.deleteProfileTabStateDirectory", "MultiInstancePersistentStore.deleteProfileStore"):
    need(sheet, token)
for rel in [sheet, proxy, J + "BrowserProfileEditorDialog.java", J + "BrowserProfileFingerprintDialog.java"]:
    assert "dialogBuilder(" not in src(rel) and "new AlertDialog" not in src(rel)
need(J + "BrowserProfilePresetPicker.java", "BrowserProfileDeviceCatalog.popular()")
# The form only previews the check. The store repeats it under the lock that guards the write.
need(J + "BrowserProfileDevicePanel.java", "BrowserProfileFingerprintStore.findConflict(mDirName, config)")
need(J + "BrowserProfileEditorDialog.java", "BrowserProfileUi.colorName(")
need(L + "browser_profile_proxy_dialog.xml", 'android:columnCount="2"')
for token in ("if (page.dirty)", "ProfileProbe.check(dir, candidate)", "revision != v.revision",
              "field.setSaveEnabled(false)", "profile_quick_port", "profile_quick_syntax"):
    need(proxy, token)
probe = J + "ProfileProbe.java"
for token in ("BrowserProfileProxyStore.matchesSaved", "SingBoxCoreManager.runningPort",
              'setEndpointIdentificationAlgorithm("HTTPS")', "status(tls) == 204"):
    need(probe, token)
assert "openConnection(" not in src(probe)
assert src(probe).count("https://connectivitycheck.gstatic.com/generate_204") == 1
assert src(proxy).count("ProfileProbe.check(") == 1
assert "SingBoxCoreManager.testConfig(" not in src(proxy)

# Track the net additions to upstream files across the series, including later removals.
def additions(filename):
    from collections import Counter
    lines = Counter()
    for patch in patches:
        for chunk in split_diffs(open(patch, encoding="utf-8").read()):
            if diff_path(chunk).endswith("/" + filename):
                for line in chunk.splitlines():
                    if line.startswith(("+", "-")) and not line.startswith(("+++", "---")):
                        lines[line[1:].strip()] += 1 if line[0] == "+" else -1
    return "\n".join(lines.elements())

activity = additions("ChromeTabbedActivity.java")
for token in ("mProfileRail", "mRailFullscreen", "BrowserProfileManagerSheet.Rail",
              "mContentContainer", "leftMargin", "FloatingActionButton"):
    assert token not in activity, token
for token in ("class Rail", "titanium_profile_rail", "ToggleRail", "profile_quick_hide",
              "profile_quick_show", "leftMargin", "FloatingActionButton"):
    assert token not in src(sheet), token
assert "if (ProfileManager.isInitialized()) refreshProfileControls();" in activity
assert "toolbar.refreshBottomBarProfileSwitcher();" in activity
assert "if (retry == null) mProfileSheet.show();" in activity
assert "mProfileSheet.showBlocked(retry);" in activity
assert ".showManager();" in additions("MainSettings.java")
assert additions("TabbedAppMenuPropertiesDelegate.java").replace(" ", "").count(
    "modelList.add(0,buildBrowserProfilesItem());") == 2
quick = src(sheet).split("public void show() {", 1)[1].split("}", 1)[0]
assert "showList();" in quick and "manage(" not in quick
assert src(sheet).count("boolean split =") == 1
checks += 21

# Secrets must never reach logcat from the profile UI.
for rel in sorted(owned):
    if rel.endswith(".java"):
        for line in src(rel).splitlines():
            if re.search(r"\bLog\.[a-z]\(", line):
                checks += 1
                assert not re.search(r"password|passwd|secret|uuid", line, re.I), \
                    f"{rel}: log line may leak a secret: {line.strip()}"

# Touch targets: every ImageButton in the profile layouts is at least 48dp.
ANDROID = "{http://schemas.android.com/apk/res/android}"
for rel in sorted(owned):
    if rel.startswith(L):
        for el in ET.fromstring(src(rel)).iter():
            if el.tag.endswith("ImageButton"):
                for dim in ("layout_width", "layout_height"):
                    v = el.get(ANDROID + dim, "")
                    m = re.fullmatch(r"(\d+)dp", v)
                    checks += 1
                    assert m and int(m.group(1)) >= 48, f"{rel}: ImageButton {dim}={v} < 48dp"

# Narrow screens: rows holding several Chips must wrap (ChipGroup, not singleLine) so a long
# chip such as a host:port proxy summary can never push its sibling off screen (Codex PR #2 P2).
APP = "{http://schemas.android.com/apk/res-auto}"
for rel in sorted(owned):
    if rel.startswith(L):
        for parent in ET.fromstring(src(rel)).iter():
            chips = [c for c in parent if c.tag.endswith(".chip.Chip")]
            if len(chips) < 2:
                continue
            checks += 2
            assert parent.tag.endswith(".chip.ChipGroup"), \
                f"{rel}: {len(chips)} chips share a non-wrapping {parent.tag}"
            assert parent.get(APP + "singleLine", "false") != "true", \
                f"{rel}: ChipGroup with several chips must wrap (singleLine=false)"
            for c in chips:
                cid = c.get(ANDROID + "id", "?")
                checks += 5
                assert c.get(ANDROID + "layout_width") == "wrap_content", f"{rel}: {cid} width"
                assert c.get(ANDROID + "ellipsize") == "end", f"{rel}: {cid} must ellipsize end"
                assert c.get(ANDROID + "singleLine") == "true", f"{rel}: {cid} must be singleLine"
                assert c.get(APP + "ensureMinTouchTargetSize") == "true", f"{rel}: {cid} touch"
                assert "Material3.Chip" in c.get("style", ""), f"{rel}: {cid} M3 chip style"
# A row has one focus target. Only the switcher switches on a row tap.
row = ET.fromstring(src(L + "browser_profile_list_item.xml"))
assert row.get(ANDROID + "minHeight") == "72dp"
assert row.get(ANDROID + "focusable") == "true"
assert not any(el.tag.endswith(("Chip", "Button")) for el in row.iter())
name = row.find(".//*[@" + ANDROID + "id='@+id/profile_item_name']")
assert name is not None and name.get(ANDROID + "maxLines") == "2"
assert name.get(ANDROID + "ellipsize") == "end"
checks += 5
for token in ("if (quick) switchProfile(info);", "else manage(info.dirName);",
              "screenWidthDp >= 760", "fontScale <= 1.35f", "manage(null)",
              "setAccessibilityPaneTitle(", "getOnBackPressedDispatcher()",
              "SOFT_INPUT_ADJUST_RESIZE", "if (selected == 1) BrowserProfileProxyDialog.mask(page)",
              "SingBoxCoreManager.runningPort(", "R.string.profile_quick_blocked",
              "create.setMinHeight(dp(48))", "R.drawable.arrow_back_24px"):
    need(sheet, token)
editor = J + "BrowserProfileEditorDialog.java"
for token in ("swatchRow.addView(swatch, touchPx, touchPx)", "dp(context, 48)",
              "swatch.setContentDescription(", "BrowserProfileUi.bindAvatar(",
              "switchNowCheck.setOnCheckedChangeListener(", "isDuplicateName("):
    need(editor, token)

# Long names from native storage must survive loading before input limits resume.
source = src(editor)
for token in ("nameInput.setHorizontallyScrolling(false)", "nameInput.setMaxLines(3)",
              "nameInput.setSelection(nameInput.length())", "trimmed.length() > MAX_NAME_LENGTH"):
    need(editor, token)
assert source.index("nameInput.setFilters(new android.text.InputFilter[0])") < source.index(
    "nameInput.setText(editing.displayName)") < source.index("nameInput.setFilters(filters)")
checks += 1

# Redesign patches: series header style, no U+2014, no literal braces inside new grd messages.
redesign = [p for p in patches if int(os.path.basename(p)[:4]) >= 25]
for p in redesign:
    text = open(p, encoding="utf-8").read()
    checks += 3
    assert text.startswith("From 0000000000000000000000000000000000000000 "), p
    assert "\nFrom: Titanium Builder <builder@titanium.local>\n" in text, p
    assert "\u2014" not in text, f"{p}: contains U+2014"
    for chunk in split_diffs(text):
        if diff_path(chunk).endswith("android_chrome_strings.grd"):
            body = "\n".join(l[1:] for l in chunk.splitlines() if l.startswith("+") and
                             not l.startswith("+++"))
            for msg in re.findall(r"<message [^>]*>(.*?)</message>", body, re.S):
                checks += 1
                assert "{" not in msg and "}" not in msg, f"brace in grd message: {msg!r}"
print(f"PASS: {len(owned)} series-owned UI files rebuilt, {checks} guard/a11y/string checks")
PY

echo "=== UI-2. BrowserProfileUiFormat JVM tests ==="
WORK_SRC="$TMP_DIR/work"
PKG_DIR="$TMP_DIR/src/org/chromium/chrome/browser/profiles"
ANN_DIR="$TMP_DIR/src/org/chromium/build/annotations"
mkdir -p "$PKG_DIR" "$ANN_DIR" "$TMP_DIR/classes"
SRC_PKG="$WORK_SRC/chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles"
cp "$SRC_PKG/BrowserProfileUiFormat.java" "$SRC_PKG/BrowserProfileFingerprintConfig.java" "$PKG_DIR/"
cp "$REPO_ROOT/tests/proxy/BrowserProfileUiFormatTest.java" "$PKG_DIR/"
cp "$SRC_PKG/BrowserProfileFingerprintStore.java" "$REPO_ROOT/tests/device/DeviceSettingsTest.java" "$PKG_DIR/"
cp "$SRC_PKG"/BrowserProfile{DeviceCatalog,LocaleCatalog,FingerprintRules}.java "$REPO_ROOT/tests/device/ProfileUniquenessTest.java" "$PKG_DIR/"
# Android's platform JSON implementation, without SDK stub methods. Allow an offline mirror.
ANDROID_JAR="${DEVICE_TEST_ANDROID_JAR:-$TMP_DIR/android-all.jar}"
if [[ -z "${DEVICE_TEST_ANDROID_JAR:-}" ]]; then
  curl -fsSL --retry 3 -o "$ANDROID_JAR" \
    https://repo.maven.apache.org/maven2/org/robolectric/android-all/4.4_r1-robolectric-1/android-all-4.4_r1-robolectric-1.jar
fi
python3 - "$ANDROID_JAR" <<'PY'
import hashlib, pathlib, sys
if hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest() != "d41d3ffa6c89398c9e8c3c3659de405994151c040b4a898fc4c885c226732e28":
    sys.exit("Unexpected Android test jar checksum")
PY
cat > "$PKG_DIR/ContextUtils.java" <<'JAVA'
package org.chromium.base;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.SharedPreferences;
public final class ContextUtils {
    public static SharedPreferences prefs;
    public static Context getApplicationContext() {
        return new ContextWrapper(null) {
            @Override public SharedPreferences getSharedPreferences(String name, int mode) {
                assert name.equals("titanium_browser_profiles");
                return prefs;
            }
        };
    }
}
JAVA
cat > "$ANN_DIR/NullMarked.java" <<'JAVA'
package org.chromium.build.annotations;
import java.lang.annotation.*;
@Retention(RetentionPolicy.CLASS)
public @interface NullMarked {}
JAVA
cat > "$ANN_DIR/Nullable.java" <<'JAVA'
package org.chromium.build.annotations;
import java.lang.annotation.*;
@Retention(RetentionPolicy.CLASS)
@Target({ElementType.TYPE_USE, ElementType.PARAMETER, ElementType.FIELD, ElementType.METHOD})
public @interface Nullable {}
JAVA
"$JAVAC" -Xlint:all -Werror -cp "$ANDROID_JAR" -d "$TMP_DIR/classes" "$ANN_DIR"/*.java "$PKG_DIR"/*.java
"$JAVA" -cp "$TMP_DIR/classes:$ANDROID_JAR" org.chromium.chrome.browser.profiles.BrowserProfileUiFormatTest
"$JAVA" -ea -cp "$TMP_DIR/classes:$ANDROID_JAR" org.chromium.chrome.browser.profiles.DeviceSettingsTest
"$JAVA" -cp "$TMP_DIR/classes:$ANDROID_JAR" org.chromium.chrome.browser.profiles.ProfileUniquenessTest
# Negative controls. The same test must fail once a check is taken out of the store or generator.
python3 - "$PKG_DIR" "$TMP_DIR" <<'PY'
from pathlib import Path
import sys
source, out = map(Path, sys.argv[1:])
store = (source / "BrowserProfileFingerprintStore.java").read_text(encoding="utf-8")
rules = (source / "BrowserProfileFingerprintRules.java").read_text(encoding="utf-8")
for name, text, old in (
        ("store", store, "if (conflict != null) return conflict.reason;"),
        ("generator", rules, "if (used.sameKey(p) != null) continue;")):
    assert text.count(old) == 1, name
    target = out / ("mutant-" + name)
    target.mkdir()
    kind = "Store" if name == "store" else "Rules"
    (target / f"BrowserProfileFingerprint{kind}.java").write_text(text.replace(old, ""), encoding="utf-8")
PY
for mutant in store generator; do
  mkdir "$TMP_DIR/mutant-$mutant/classes"
  "$JAVAC" -cp "$TMP_DIR/classes:$ANDROID_JAR" -d "$TMP_DIR/mutant-$mutant/classes" "$TMP_DIR/mutant-$mutant"/*.java
  if "$JAVA" -cp "$TMP_DIR/mutant-$mutant/classes:$TMP_DIR/classes:$ANDROID_JAR" \
      org.chromium.chrome.browser.profiles.ProfileUniquenessTest >"$TMP_DIR/mutant-$mutant.log" 2>&1; then
    echo "FAIL: the uniqueness test passed without the $mutant check"; exit 1
  fi
  grep -qE "duplicate web-visible|same values, new seed|rejected" "$TMP_DIR/mutant-$mutant.log"
done
echo "PASS: removing either uniqueness check makes the test fail"

echo "=== UI-3. Exercise profile switch completion with a fake Activity ==="
python3 - "$REPO_ROOT" "$TMP_DIR/SwitchTest.java" <<'PY'
from pathlib import Path
import subprocess
import sys

root, output = map(Path, sys.argv[1:])

activity = Path("chrome/android/java/src/org/chromium/chrome/browser/ChromeTabbedActivity.java")
patches = root / "patches"
source = next(patches.glob("0009-*.patch")).read_text().split("+++ b/" + str(activity), 1)[1]
source = source.split("diff --git", 1)[0]
target = output.parent / activity
target.parent.mkdir(parents=True)
target.write_text("".join(line[1:] for line in source.splitlines(True) if line.startswith("+")))
subprocess.run(["git", "apply", "--include=" + str(activity), next(patches.glob("0036-*.patch"))],
               cwd=output.parent, check=True)
callback = target.read_text().split("(Boolean success) -> {", 1)[1].split("});", 1)[0]
output.write_text("""
class SwitchTest {
    boolean mIsSwitchingBrowserProfile = true;
    boolean finishing, destroyed;
    boolean isFinishing() { return finishing; }
    boolean isDestroyed() { return destroyed; }
    static int messages, switches, reloads, recreates;
    static class R { static class string { static int browser_profile_error_switch_failed; } }
    static class Toast {
        static int LENGTH_LONG;
        static Toast makeText(SwitchTest activity, int id, int duration) { return new Toast(); }
        void show() { messages++; }
    }
    static class TabStateDirectory {
        static void setActiveProfileDirectoryName(String name) { switches++; }
    }
    static class MultiInstancePersistentStore {
        static void reloadForProfileChange() { reloads++; }
    }
    void recreate() { recreates++; }
    void complete(Boolean success) {
        String dirName = "Work";
""" + callback.split("overridePendingTransition", 1)[0] + """
    }
    public static void main(String[] args) {
        SwitchTest activity = new SwitchTest();
        activity.complete(false);
        assert !activity.mIsSwitchingBrowserProfile && messages == 1;
        activity.complete(null);
        assert messages == 2;
        activity.finishing = true;
        activity.complete(false);
        activity.finishing = false;
        activity.destroyed = true;
        activity.complete(false);
        assert messages == 2 && switches == 0 && reloads == 0 && recreates == 0;
        activity.destroyed = false;
        activity.complete(true);
        assert messages == 2 && switches == 1 && reloads == 1 && recreates == 1;
    }
}
""")
PY
"$JAVA" -ea "$TMP_DIR/SwitchTest.java"

echo "=== UI-4. Run the manager selection logic on compact and expanded windows ==="
python3 - "$WORK_SRC/chrome/android/java/src/org/chromium/chrome/browser/profiles/BrowserProfileManagerSheet.java" "$TMP_DIR/NavigationTest.java" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
selection = source.split("private void manage(", 1)[1].split("boolean split =", 1)[1]
selection = selection.split("Runnable back =", 1)[0]
selection = selection.replace("mContext.getResources().getConfiguration().", "")
Path(sys.argv[2]).write_text("""
import java.util.*;
class NavigationTest {
    static class BrowserProfileInfo {
        String dirName, displayName;
        boolean isActive;
        BrowserProfileInfo(int index) {
            dirName = "P" + index;
            displayName = "Hồ sơ làm việc ".repeat(3).substring(0, 40);
            isActive = index == 47;
        }
    }
    static List<BrowserProfileInfo> profiles = new ArrayList<>();
    static String open(int screenWidthDp, float fontScale, String directory) {
        boolean split = """ + selection + """
        return (split ? "split" : detailOnly ? "detail" : "list")
                + "/" + (selection == null ? "" : selection.dirName);
    }
    public static void main(String[] args) {
        assert open(376, 1, null).equals("list/");
        assert open(900, 1, null).equals("split/");
        for (int n = 0; n < 100; n++) profiles.add(new BrowserProfileInfo(n));
        for (String language : List.of("vi", "en")) {
            Locale.setDefault(Locale.forLanguageTag(language));
            assert open(376, 1, null).equals("list/");
            assert open(376, 2, "P99").equals("detail/P99");
            assert open(759, 1, "P0").equals("detail/P0");
            assert open(760, 1.35f, null).equals("split/P47");
            assert open(900, 1, "P99").equals("split/P99");
            assert open(900, 2, null).equals("list/");
            assert open(900, 2, "P47").equals("detail/P47");
            assert open(376, 1, "deleted").equals("list/");
        }
    }
}
""")
PY
"$JAVA" -ea "$TMP_DIR/NavigationTest.java"
