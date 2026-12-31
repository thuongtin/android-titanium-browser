package org.chromium.chrome.browser.profiles;

import android.content.SharedPreferences;

import org.chromium.base.ContextUtils;
import org.chromium.chrome.browser.profiles.BrowserProfileFingerprintStore.SaveResult;

import java.lang.reflect.Proxy;
import java.util.HashMap;
import java.util.Map;

public final class DeviceSettingsTest {
    private static final String KEY = "profile_fp_A";
    private static final Map<String, Object> memory = new HashMap<>();
    private static boolean fail;
    private static int commits;

    private static SharedPreferences.Editor editor() {
        Map<String, Object> edits = new HashMap<>();
        return (SharedPreferences.Editor) Proxy.newProxyInstance(
                DeviceSettingsTest.class.getClassLoader(),
                new Class<?>[] {SharedPreferences.Editor.class},
                (proxy, method, args) -> {
                    switch (method.getName()) {
                        case "putString":
                        case "remove":
                            edits.put((String) args[0], args.length == 1 ? null : args[1]);
                            return proxy;
                        case "apply":
                        case "commit":
                            edits.forEach((key, value) -> {
                                if (value == null) memory.remove(key);
                                else memory.put(key, value);
                            });
                            if (method.getName().equals("apply")) return null;
                            commits++;
                            return !fail;
                        default:
                            throw new AssertionError(method);
                    }
                });
    }

    public static void main(String[] args) {
        ContextUtils.prefs = (SharedPreferences) Proxy.newProxyInstance(
                DeviceSettingsTest.class.getClassLoader(),
                new Class<?>[] {SharedPreferences.class},
                (proxy, method, params) -> {
                    switch (method.getName()) {
                        case "getString": return (String) memory.get(params[0]);
                        case "getAll": return new HashMap<>(memory);
                        case "edit": return editor();
                        default: throw new AssertionError(method);
                    }
                });
        String seed = "ab".repeat(32);
        var draft = new BrowserProfileFingerprintConfig(true, "jp_s24", seed);
        String legacy = "{\"enabled\":true,\"presetId\":\"jp_s24\",\"seedHex\":\"" + seed + "\"}";
        assert legacy.equals(draft.toJson());
        memory.put(KEY, "{ \"seedHex\" : \"" + seed.toUpperCase(java.util.Locale.US)
                + "\", \"presetId\":\"jp_\\u007324\",\n \"enabled\": true }");
        assert legacy.equals(BrowserProfileFingerprintStore.get("A").toJson());
        for (Object bad : new Object[] {123, "", "{}", legacy + "{}", legacy + "x",
                legacy.replace("true", "\"true\""), legacy.replace("true", "null"),
                legacy.replace("jp_s24", "unknown"), legacy.replace(seed, ""),
                legacy.replace(seed, "broken"), legacy.replace("true", "true,\"enabled\":false"),
                legacy.replace("true", "true,\"version\":2"), legacy.substring(0, 40)}) {
            memory.put(KEY, bad);
            var snapshot = BrowserProfileFingerprintStore.snapshot("A");
            assert !snapshot.editable && !snapshot.config.enabled : bad;
            assert BrowserProfileFingerprintStore.save("A", snapshot, draft) == SaveResult.UNSUPPORTED;
            assert bad.equals(memory.get(KEY)) && commits == 0;
        }
        memory.clear();
        var empty = BrowserProfileFingerprintStore.snapshot("A");
        assert empty.editable;
        fail = true;
        assert BrowserProfileFingerprintStore.save("A", empty, draft) == SaveResult.WRITE_FAILED;
        assert !memory.containsKey(KEY);
        fail = false;
        assert BrowserProfileFingerprintStore.save("A", empty, draft) == SaveResult.SAVED;
        assert legacy.equals(memory.get(KEY));
        var old = BrowserProfileFingerprintStore.snapshot("A");
        assert BrowserProfileFingerprintStore.save("B", old, draft) == SaveResult.CONFLICT;
        var off = BrowserProfileFingerprintConfig.disabled();
        memory.put(KEY, off.toJson());
        assert BrowserProfileFingerprintStore.save("A", old, draft) == SaveResult.CONFLICT;
        memory.put(KEY, legacy);
        fail = true;
        assert BrowserProfileFingerprintStore.save("A", old, off) == SaveResult.WRITE_FAILED;
        assert legacy.equals(memory.get(KEY));
        fail = false;
        assert BrowserProfileFingerprintStore.save("A", old, off) == SaveResult.SAVED;
        var latest = BrowserProfileFingerprintStore.snapshot("A");
        assert !latest.config.enabled && latest.editable;
        assert BrowserProfileFingerprintStore.save("A", latest, draft) == SaveResult.SAVED;
        assert BrowserProfileFingerprintStore.save("A", old, off) == SaveResult.CONFLICT;
        memory.put("profile_fp_B", legacy);
        var active = BrowserProfileFingerprintStore.snapshot("A");
        var disabled = new BrowserProfileFingerprintConfig(false, draft.presetId, seed);
        assert BrowserProfileFingerprintStore.save("A", active, disabled) == SaveResult.SAVED;
        var reopened = BrowserProfileFingerprintStore.snapshot("A");
        assert reopened.hasSettings && !reopened.config.enabled;
        assert seed.equals(reopened.config.seedHex) && "jp_s24".equals(reopened.config.presetId);
        assert BrowserProfileFingerprintStore.save("A", active, null) == SaveResult.CONFLICT;
        fail = true;
        assert BrowserProfileFingerprintStore.save("A", reopened, null) == SaveResult.WRITE_FAILED;
        assert disabled.toJson().equals(memory.get(KEY));
        fail = false;
        assert BrowserProfileFingerprintStore.save("A", reopened, null) == SaveResult.SAVED;
        assert !BrowserProfileFingerprintStore.snapshot("A").hasSettings;
        assert !memory.containsKey(KEY) && legacy.equals(memory.remove("profile_fp_B"));
        assert BrowserProfileFingerprintStore.save("A", reopened, draft) == SaveResult.CONFLICT;
        assert BrowserProfileFingerprintStore.save(
                "A", BrowserProfileFingerprintStore.snapshot("A"), draft) == SaveResult.SAVED;
        fail = true;
        assert !BrowserProfileFingerprintStore.remove("A");
        fail = false;
        assert BrowserProfileFingerprintStore.remove("A");
        assert BrowserProfileFingerprintStore.save("A", empty, draft) == SaveResult.CONFLICT;
        assert memory.isEmpty();
        System.out.println("PASS: device settings JSON, write failure, retry, delete and stale drafts");
    }
}
