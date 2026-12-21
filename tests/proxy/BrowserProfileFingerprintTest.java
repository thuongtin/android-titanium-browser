package org.chromium.chrome.browser.profiles;

import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Standalone JVM unit tests for deterministic per-profile fingerprint config and presets. */
public final class BrowserProfileFingerprintTest {
    private static int sAssertions;

    private static void check(boolean cond, String msg) {
        if (!cond) {
            throw new AssertionError("FAIL: " + msg);
        }
        sAssertions++;
    }

    public static void main(String[] args) {
        testSeedGenerationAndValidation();
        testDeterministicNoiseSeedDerivation();
        testPresetCatalogCrossSurfaceConsistency();
        testJsonSerializationAndRedaction();
        testRegenerateAndEnsureSeed();
        System.out.println(
                "ALL_FINGERPRINT_JVM_TESTS_PASSED (" + sAssertions + " assertions)");
    }

    private static void testSeedGenerationAndValidation() {
        Set<String> seen = new HashSet<>();
        for (int i = 0; i < 64; i++) {
            String s = BrowserProfileFingerprintConfig.generateSeedHex();
            check(s.length() == 64, "256-bit seed must be 64 hex chars");
            check(BrowserProfileFingerprintConfig.isValidSeedHex(s), "generated seed valid");
            check(s.equals(s.toLowerCase()), "generated seed lowercase");
            check(seen.add(s), "CSPRNG seed uniqueness");
        }
        check(!BrowserProfileFingerprintConfig.isValidSeedHex(null), "null seed invalid");
        check(!BrowserProfileFingerprintConfig.isValidSeedHex(""), "empty seed invalid");
        check(!BrowserProfileFingerprintConfig.isValidSeedHex("abcd"), "short seed invalid");
        check(
                !BrowserProfileFingerprintConfig.isValidSeedHex(
                        "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"),
                "non-hex seed invalid");

        String seed = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        BrowserProfileFingerprintConfig cfg =
                new BrowserProfileFingerprintConfig(
                        true, BrowserProfileFingerprintConfig.PRESET_US_PIXEL9, seed);
        check("012345…abcdef".equals(cfg.shortSeed()), "shortSeed format");
    }

    private static void testDeterministicNoiseSeedDerivation() {
        String seedA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        String seedB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

        long a1 =
                BrowserProfileFingerprintConfig.deriveNoiseSeed(
                        seedA, "https://browserleaks.com", "canvas2d");
        long a2 =
                BrowserProfileFingerprintConfig.deriveNoiseSeed(
                        seedA, "https://browserleaks.com", "canvas2d");
        check(a1 == a2, "same (seed, origin, surface) must be deterministic");

        long b1 =
                BrowserProfileFingerprintConfig.deriveNoiseSeed(
                        seedB, "https://browserleaks.com", "canvas2d");
        check(a1 != b1, "different seed must yield different noise seed");

        long otherOrigin =
                BrowserProfileFingerprintConfig.deriveNoiseSeed(
                        seedA, "https://amiunique.org", "canvas2d");
        check(a1 != otherOrigin, "different origin must yield different noise seed");

        long webgl =
                BrowserProfileFingerprintConfig.deriveNoiseSeed(
                        seedA, "https://browserleaks.com", "webgl");
        long audio =
                BrowserProfileFingerprintConfig.deriveNoiseSeed(
                        seedA, "https://browserleaks.com", "audio");
        check(a1 != webgl && a1 != audio && webgl != audio, "distinct surface domains");
    }

    private static void testPresetCatalogCrossSurfaceConsistency() {
        List<BrowserProfileFingerprintConfig.Preset> presets =
                BrowserProfileFingerprintConfig.getPresets();
        check(presets.size() >= 6, "at least 6 realistic presets");

        Set<String> ids = new HashSet<>();
        Set<String> timezones = new HashSet<>();
        Set<String> uas = new HashSet<>();

        for (BrowserProfileFingerprintConfig.Preset p : presets) {
            check(ids.add(p.id), "unique preset id: " + p.id);
            check(timezones.add(p.timezone), "unique preset timezone: " + p.timezone);
            check(uas.add(p.userAgent), "unique preset UA: " + p.id);

            // Cross-surface UA <-> Client Hints consistency
            String androidMajor = p.platformVersion.split("\\.")[0];
            check(
                    p.userAgent.contains("Linux; Android " + androidMajor + "; " + p.model + ")"),
                    "UA must match platformVersion and model for " + p.id);
            check(
                    p.userAgent.contains("Chrome/159.0.8154.112 Mobile"),
                    "UA must match Chromium 159 mobile engine for " + p.id);
            check(
                    p.acceptLanguages.startsWith(p.shortTag),
                    "acceptLanguages must start with shortTag for " + p.id);
            check(
                    p.hardwareConcurrency == 4
                            || p.hardwareConcurrency == 6
                            || p.hardwareConcurrency == 8,
                    "realistic hardwareConcurrency for " + p.id);
            check(
                    p.deviceMemory == 4.0f || p.deviceMemory == 8.0f,
                    "realistic deviceMemory for " + p.id);
            check(
                    p.screenWidth >= 360 && p.screenWidth <= 440,
                    "realistic Android CSS width for " + p.id);
            check(
                    p.screenHeight >= 760 && p.screenHeight <= 960,
                    "realistic Android CSS height for " + p.id);
            check(
                    p.webglRenderer.contains(p.webglVendor),
                    "WebGL renderer must match vendor for " + p.id);
            check(p.summaryText().contains(p.timezone), "summary contains timezone");
        }

        // Unknown preset falls back cleanly to default preset
        check(
                BrowserProfileFingerprintConfig.PRESET_US_PIXEL9.equals(
                        BrowserProfileFingerprintConfig.findPreset("unknown_preset").id),
                "unknown preset fallback");
    }

    private static void testJsonSerializationAndRedaction() {
        String seed = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef";
        BrowserProfileFingerprintConfig orig =
                new BrowserProfileFingerprintConfig(
                        true, BrowserProfileFingerprintConfig.PRESET_JP_S24, seed);
        String json = orig.toJson();
        BrowserProfileFingerprintConfig parsed = BrowserProfileFingerprintConfig.fromJson(json);

        check(parsed.enabled, "parsed enabled true");
        check(
                BrowserProfileFingerprintConfig.PRESET_JP_S24.equals(parsed.presetId),
                "parsed presetId");
        check(seed.equals(parsed.seedHex), "parsed seedHex");
        check("FP · ja-JP".equals(parsed.toBadgeText()), "badge text for JP preset");
        check(!parsed.toString().contains(seed), "toString must not expose full 64-char seed");

        // Disabled & corrupt JSON safety
        BrowserProfileFingerprintConfig disabled = BrowserProfileFingerprintConfig.fromJson(null);
        check(!disabled.enabled, "null json yields disabled");
        check("".equals(disabled.toBadgeText()), "disabled badge is empty");

        BrowserProfileFingerprintConfig corrupt =
                BrowserProfileFingerprintConfig.fromJson("{broken json");
        check(!corrupt.enabled, "corrupt json yields disabled");
    }

    private static void testRegenerateAndEnsureSeed() {
        BrowserProfileFingerprintConfig noSeed =
                new BrowserProfileFingerprintConfig(
                        true, BrowserProfileFingerprintConfig.PRESET_VN_S23, "");
        BrowserProfileFingerprintConfig ensured = noSeed.ensureSeed();
        check(BrowserProfileFingerprintConfig.isValidSeedHex(ensured.seedHex), "ensureSeed fills");
        check(ensured.enabled, "ensureSeed preserves enabled");
        check(
                BrowserProfileFingerprintConfig.PRESET_VN_S23.equals(ensured.presetId),
                "ensureSeed preserves preset");

        BrowserProfileFingerprintConfig regen = ensured.withRegeneratedSeed();
        check(BrowserProfileFingerprintConfig.isValidSeedHex(regen.seedHex), "regen seed valid");
        check(!regen.seedHex.equals(ensured.seedHex), "regen seed differs from previous");
    }
}
