package org.chromium.chrome.browser.profiles;

import android.content.SharedPreferences;

import org.chromium.base.ContextUtils;
import org.chromium.chrome.browser.profiles.BrowserProfileDeviceCatalog.Device;
import org.chromium.chrome.browser.profiles.BrowserProfileFingerprintConfig.Preset;
import org.chromium.chrome.browser.profiles.BrowserProfileFingerprintRules.Field;
import org.chromium.chrome.browser.profiles.BrowserProfileFingerprintRules.Usage;
import org.chromium.chrome.browser.profiles.BrowserProfileFingerprintStore.SaveResult;

import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.atomic.AtomicInteger;

/** Uniqueness and consistency of generated profiles, through the real store and parser. */
public final class ProfileUniquenessTest {
    private static final String PREFIX = "profile_fp_";
    private static final Map<String, Object> memory = new HashMap<>();
    private static final String VI = "vi-VN,vi,en-US,en";
    private static final String HCM = "Asia/Ho_Chi_Minh";

    private static void check(boolean ok, Object message) {
        if (!ok) throw new AssertionError(message);
    }

    private static SharedPreferences.Editor editor() {
        Map<String, Object> edits = new HashMap<>();
        return (SharedPreferences.Editor) Proxy.newProxyInstance(
                ProfileUniquenessTest.class.getClassLoader(),
                new Class<?>[] {SharedPreferences.Editor.class},
                (proxy, method, args) -> {
                    if (method.getName().equals("commit")) {
                        synchronized (memory) {
                            edits.forEach((k, v) -> {
                                if (v == null) memory.remove(k);
                                else memory.put(k, v);
                            });
                        }
                        return true;
                    }
                    edits.put((String) args[0], args.length == 1 ? null : args[1]);
                    return proxy;
                });
    }

    private static SaveResult save(String dir, BrowserProfileFingerprintConfig config) {
        return BrowserProfileFingerprintStore.save(
                dir, BrowserProfileFingerprintStore.snapshot(dir), config);
    }

    /** Independent of the production key: lists what a page reads, straight from storage. */
    private static List<String> observed() {
        List<String> all = new ArrayList<>();
        Set<String> seeds = new HashSet<>();
        for (Map.Entry<String, Object> e : memory.entrySet()) {
            var config = BrowserProfileFingerprintConfig.parseStored((String) e.getValue());
            check(config != null, "unreadable " + e);
            if (!config.enabled) continue;
            check(seeds.add(config.seedHex), "seed reused by " + e.getKey());
            Preset p = config.getPreset();
            check(BrowserProfileFingerprintRules.problems(p).isEmpty(), e);
            check(p.userAgent.contains("Android " + p.androidMajor + "; " + p.model + ")"), e);
            check(p.platformVersion.equals(p.androidMajor + ".0.0"), e);
            check(p.webglRenderer.startsWith("ANGLE (" + p.webglVendor + ", "), e);
            all.add(p.userAgent + p.platformVersion + p.model + p.acceptLanguages + p.timezone
                    + p.screenWidth + "x" + p.screenHeight + "@" + p.deviceScaleFactor() + " "
                    + p.hardwareConcurrency + " " + p.deviceMemory + p.webglRenderer);
        }
        return all;
    }

    private static void distinct(int expected) {
        List<String> all = observed();
        check(all.size() == expected, "count " + all.size());
        check(new HashSet<>(all).size() == expected, "duplicate web-visible settings");
    }

    private static void create(int count, long seed, boolean fixedLocale) {
        memory.clear();
        Random random = new Random(seed);
        List<String> tags = BrowserProfileLocaleCatalog.languages();
        Usage used = new Usage();
        for (int i = 0; i < count; i++) {
            String tag = fixedLocale ? "vi-VN" : tags.get(random.nextInt(tags.size()));
            List<String> zones = BrowserProfileLocaleCatalog.suggestedZones(tag);
            String zone = zones.get(random.nextInt(zones.size()));
            String languages = BrowserProfileLocaleCatalog.acceptLanguages(tag);
            var config = BrowserProfileFingerprintRules.generate(used, languages, zone, null, random);
            check(config != null, "ran out at " + i);
            check(config.getPreset().timezone.equals(zone), "zone changed");
            check(config.getPreset().acceptLanguages.equals(languages), "language changed");
            used.add("P" + i, config);
            // The first hundred go through the store, which checks everything again.
            if (i < 100) check(save("P" + i, config) == SaveResult.SAVED, "rejected " + i);
            else memory.put(PREFIX + "P" + i, config.toJson());
        }
        distinct(count);
    }

    private static BrowserProfileFingerprintConfig make(Device device) {
        return BrowserProfileFingerprintRules.generate(
                BrowserProfileFingerprintStore.usage(""), VI, HCM, device, new Random(5));
    }

    private static void rejectsDuplicates() {
        memory.clear();
        Device pixel = BrowserProfileDeviceCatalog.find("tokay");
        var first = make(pixel);
        check(save("A", first) == SaveResult.SAVED, "first");
        // A different seed alone must not make a second profile acceptable.
        var copy = first.withRegeneratedSeed();
        check(save("B", copy) == SaveResult.DUPLICATE, "same values, new seed");
        check(!memory.containsKey(PREFIX + "B"), "duplicate was written");
        var conflict = BrowserProfileFingerprintStore.findConflict("B", copy);
        check(conflict != null && conflict.directory.equals("A"), "names the other profile");
        var second = make(pixel);
        check(save("B", second.withSeed(first.seedHex)) == SaveResult.DUPLICATE_SEED, "same seed");
        check(save("B", second) == SaveResult.SAVED, "another variant");
        check(save("A", first.withRegeneratedSeed()) == SaveResult.SAVED, "never conflicts with itself");
        // Off, then taken by someone else, then on again.
        check(save("A", first.withEnabled(false)) == SaveResult.SAVED, "off");
        check(save("C", copy) == SaveResult.SAVED, "free while A is off");
        check(save("A", first) == SaveResult.DUPLICATE, "turning on checks again");
        // Delete and create again.
        check(BrowserProfileFingerprintStore.remove("C"), "delete");
        check(save("D", copy) == SaveResult.SAVED, "free after deletion");
        distinct(2);
        // An unreadable record is never treated as unique.
        memory.put(PREFIX + "X", "{broken");
        check(make(pixel) == null, "offered a setup next to an unreadable record");
        var other = BrowserProfileFingerprintConfig.custom(true,
                second.getPreset().withLocale("ja-JP,ja,en-US,en", "Asia/Tokyo"), "e".repeat(64));
        check(save("E", other) == SaveResult.UNVERIFIED, "unreadable record");
        check(save("B", second.withEnabled(false)) == SaveResult.SAVED, "turning off still works");
        check(memory.get(PREFIX + "X").equals("{broken"), "unreadable record kept");
        // Clearing that record is allowed, unless it changed since the editor opened.
        var stale = BrowserProfileFingerprintStore.snapshot("X");
        memory.put(PREFIX + "X", "{changed");
        check(BrowserProfileFingerprintStore.save("X", stale, null) == SaveResult.CONFLICT, "stale");
        check(save("X", other) == SaveResult.UNSUPPORTED, "replaced an unreadable record");
        check(save("X", null) == SaveResult.SAVED && !memory.containsKey(PREFIX + "X"), "clear");
        check(save("E", other) == SaveResult.SAVED, "still blocked after clearing");
        check(BrowserProfileFingerprintStore.remove("E"), "remove");
        memory.put(PREFIX + "X", "{broken");
        // Leftovers of a deleted profile must not block every new one, but its values stay used.
        BrowserProfileFingerprintStore.setProfileLookup(directory -> !directory.equals("X"));
        check(save("E", other) == SaveResult.SAVED, "blocked by a deleted profile");
        BrowserProfileFingerprintStore.setProfileLookup(directory -> true);
    }

    private static void upgrades() {
        memory.clear();
        String old = "{\"enabled\":true,\"presetId\":\"uk_pixel8\",\"seedHex\":\"%s\"}";
        String a = String.format(old, "a".repeat(64));
        String b = String.format(old, "b".repeat(64));
        memory.put(PREFIX + "A", a);
        memory.put(PREFIX + "B", b);
        var config = BrowserProfileFingerprintStore.get("A");
        Preset p = config.getPreset();
        check(config.toJson().equals(a), "old record changed");
        check(p.deviceScaleFactor() == 0f && p.screenWidth == 412 && p.screenHeight == 915
                && p.hardwareConcurrency == 8 && p.timezone.equals("Europe/London"), "old values");
        // Existing duplicates are reported and left alone.
        var conflict = BrowserProfileFingerprintStore.findConflict("A", config);
        check(conflict != null && conflict.reason == SaveResult.DUPLICATE, "warns");
        check(memory.get(PREFIX + "A").equals(a) && memory.get(PREFIX + "B").equals(b), "changed");
        // An old preset reports the real pixel ratio, so it may equal any configured one.
        Usage used = new Usage();
        used.add("A", config);
        for (int density : new int[] {356, 420, 480}) {
            Preset same = Preset.custom("shiba", "Pixel 8", p.model, 15, 412, 915, density, 8, 8,
                    p.gpu(), p.acceptLanguages, p.timezone);
            check("A".equals(used.sameKey(same)), "legacy against density " + density);
        }
        // Changing only the locale keeps the old hardware and stays readable.
        var moved = BrowserProfileFingerprintConfig.custom(true, p.withLocale(VI, HCM), config.seedHex);
        check(save("A", moved) == SaveResult.SAVED, "locale edit");
        check(BrowserProfileFingerprintStore.get("A").sameAs(moved), "round trip");
        check(moved.getPreset().userAgent.equals(p.userAgent), "hardware changed");
        for (String bad : new String[] {
                moved.toJson().replace("\"version\":2", "\"version\":3"),
                moved.toJson().replace("Asia/Ho_Chi_Minh", "Mars/Base"),
                moved.toJson().replace("\"cores\":8", "\"cores\":0"),
                moved.toJson().replace("\"cores\":8", "\"cores\":\"8\""),
                moved.toJson().replace("\"cores\":8,", ""),
                moved.toJson().replace("{", "{\"presetId\":\"uk_pixel8\",")}) {
            check(BrowserProfileFingerprintConfig.parseStored(bad) == null, bad);
        }
    }

    private static void consistency() {
        Preset p = make(BrowserProfileDeviceCatalog.find("shiba")).getPreset();
        check(p.hardwareConcurrency == 9 && p.density == 420, p.summaryText());
        check(problem(p, 12, p.density, 9, 8, p.gpu()).equals(EnumSet.of(Field.ANDROID)), "Android");
        check(problem(p, 15, 480, 9, 8, p.gpu()).equals(EnumSet.of(Field.DISPLAY)), "display");
        check(problem(p, 15, p.density, 8, 8, p.gpu()).equals(EnumSet.of(Field.CORES)), "cores");
        check(problem(p, 15, p.density, 9, 4, p.gpu()).equals(EnumSet.of(Field.MEMORY)), "memory");
        check(problem(p, 15, p.density, 9, 8, "Adreno (TM) 750").equals(EnumSet.of(Field.GPU)), "GPU");
        memory.clear();
        var wrong = BrowserProfileFingerprintConfig.custom(true, Preset.custom(p.deviceId, "", p.model,
                12, p.screenWidth, p.screenHeight, p.density, 9, 8, p.gpu(), VI, HCM), "");
        check(save("A", wrong) == SaveResult.INCONSISTENT && memory.isEmpty(), "store refuses it");
    }

    private static EnumSet<Field> problem(
            Preset p, int android, int density, int cores, int memory, String gpu) {
        return BrowserProfileFingerprintRules.problems(Preset.custom(p.deviceId, p.name(), p.model,
                android, p.screenWidth, p.screenHeight, density, cores, memory, gpu,
                p.acceptLanguages, p.timezone));
    }

    /** Eight windows race with the same draft. Exactly one may win each round. */
    private static void parallel() throws Exception {
        memory.clear();
        for (int round = 0; round < 25; round++) {
            var draft = make(null);
            var barrier = new CyclicBarrier(8);
            var saved = new AtomicInteger();
            List<Thread> threads = new ArrayList<>();
            for (int i = 0; i < 8; i++) {
                String dir = "R" + round + "_" + i;
                Thread thread = new Thread(() -> {
                    try {
                        barrier.await();
                    } catch (Exception e) {
                        throw new AssertionError(e);
                    }
                    if (save(dir, draft.withRegeneratedSeed()) == SaveResult.SAVED) {
                        saved.incrementAndGet();
                    }
                });
                threads.add(thread);
                thread.start();
            }
            for (Thread thread : threads) thread.join();
            check(saved.get() == 1, "winners " + saved.get());
        }
        distinct(25);
    }

    /** Uses up one language and time zone. The generator must stop with null, not loop. */
    private static int exhaust() {
        Usage used = new Usage();
        Random random = new Random(9);
        Device device = BrowserProfileDeviceCatalog.find("tokay");
        int variants = 0;
        while (true) {
            var next = BrowserProfileFingerprintRules.generate(used, VI, HCM, device, random);
            if (next == null) break;
            used.add("V" + variants++, next);
        }
        check(variants == 4 * device.displays.size(), "variants " + variants);
        int total = 0;
        for (Device d : BrowserProfileDeviceCatalog.all()) {
            check(d.displays.get(0).width >= 340 && d.displays.get(0).width <= 480, d.id);
            total += d.models.size() * d.memory.size() * d.displays.size()
                    * (d.maxAndroid - d.minAndroid + 1);
        }
        used.unreadable = "X";
        check(BrowserProfileFingerprintRules.generate(used, VI, HCM, null, random) == null,
                "offered a setup without being able to check it");
        return total;
    }

    public static void main(String[] args) throws Exception {
        ContextUtils.prefs = (SharedPreferences) Proxy.newProxyInstance(
                ProfileUniquenessTest.class.getClassLoader(),
                new Class<?>[] {SharedPreferences.class},
                (proxy, method, params) -> {
                    synchronized (memory) {
                        switch (method.getName()) {
                            case "getString": return memory.get(params[0]);
                            case "getAll": return new HashMap<>(memory);
                            case "edit": return editor();
                            default: throw new AssertionError(method);
                        }
                    }
                });
        for (int seed = 1; seed <= 20; seed++) {
            create(100, seed, false);
            create(100, seed, true);
        }
        for (int seed = 21; seed <= 30; seed++) {
            create(1000, seed, false);
            create(1000, seed, true);
        }
        rejectsDuplicates();
        upgrades();
        consistency();
        parallel();
        int total = exhaust();
        check(BrowserProfileDeviceCatalog.all().size() >= 40 && total >= 1000, "catalog too small");
        System.out.println("PASS: " + BrowserProfileDeviceCatalog.all().size() + " phones, " + total
                + " setups per locale; 40x100 and 20x1000 profiles, 0 shared keys, 0 shared seeds");
    }
}
