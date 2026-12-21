package org.chromium.chrome.browser.profiles;

import java.util.Random;

/**
 * JVM tests for the pure-Java profile UI helpers: error classification, secret-free detail
 * shortening, endpoint/protocol formatting and fingerprint preset descriptors.
 */
public final class BrowserProfileUiFormatTest {
    private static int sAssertions;

    private static void check(boolean condition, String message) {
        sAssertions++;
        if (!condition) throw new AssertionError(message);
    }

    private static void checkEq(Object expected, Object actual, String message) {
        sAssertions++;
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError(message + ": expected <" + expected + "> got <" + actual + ">");
        }
    }

    private static void testClassifySuccess() {
        checkEq(BrowserProfileUiFormat.RESULT_CONNECTED,
                BrowserProfileUiFormat.classifyTestResult(true, "Connected"), "plain ok");
        checkEq(BrowserProfileUiFormat.RESULT_CONNECTED,
                BrowserProfileUiFormat.classifyTestResult(true, null), "null ok");
        checkEq(BrowserProfileUiFormat.RESULT_CONFIG_VALID,
                BrowserProfileUiFormat.classifyTestResult(true, "Config validated"), "validated");
        checkEq(BrowserProfileUiFormat.RESULT_CONFIG_VALID_UDP,
                BrowserProfileUiFormat.classifyTestResult(
                        true, "Config valid (QUIC/UDP; TCP probe skipped)"),
                "quic");
        check(BrowserProfileUiFormat.isSuccess(BrowserProfileUiFormat.RESULT_CONNECTED), "s0");
        check(BrowserProfileUiFormat.isSuccess(BrowserProfileUiFormat.RESULT_CONFIG_VALID), "s1");
        check(BrowserProfileUiFormat.isSuccess(BrowserProfileUiFormat.RESULT_CONFIG_VALID_UDP),
                "s2");
        for (int code = BrowserProfileUiFormat.ERROR_TIMEOUT;
                code <= BrowserProfileUiFormat.ERROR_GENERIC; code++) {
            check(!BrowserProfileUiFormat.isSuccess(code), "error code is not success: " + code);
        }
        // A failure is never reported as success even when the text looks like one.
        checkEq(BrowserProfileUiFormat.ERROR_GENERIC,
                BrowserProfileUiFormat.classifyTestResult(false, "Config validated"),
                "failed validated text stays an error");
    }

    private static void expectError(int expected, String detail) {
        checkEq(expected, BrowserProfileUiFormat.classifyError(detail), "classify '" + detail + "'");
        checkEq(expected, BrowserProfileUiFormat.classifyTestResult(false, detail),
                "classifyTestResult '" + detail + "'");
    }

    private static void testClassifyErrors() {
        expectError(BrowserProfileUiFormat.ERROR_GENERIC, "");
        checkEq(BrowserProfileUiFormat.ERROR_GENERIC, BrowserProfileUiFormat.classifyError(null),
                "null detail");
        expectError(BrowserProfileUiFormat.ERROR_REFUSED,
                "failed to connect to /203.0.113.9 (port 1080) from /192.168.1.20 (port 40000)"
                        + " after 5000ms: isConnected failed: ECONNREFUSED (Connection refused)");
        expectError(BrowserProfileUiFormat.ERROR_TIMEOUT,
                "failed to connect to /203.0.113.9 (port 1080) after 5000ms");
        expectError(BrowserProfileUiFormat.ERROR_TIMEOUT, "connect timed out");
        expectError(BrowserProfileUiFormat.ERROR_TIMEOUT, "ETIMEDOUT (Connection timed out)");
        expectError(BrowserProfileUiFormat.ERROR_DNS,
                "Unable to resolve host \"proxy.invalid\": No address associated with hostname");
        expectError(BrowserProfileUiFormat.ERROR_DNS, "java.net.UnknownHostException: x");
        expectError(BrowserProfileUiFormat.ERROR_UNREACHABLE,
                "connect failed: ENETUNREACH (Network is unreachable)");
        expectError(BrowserProfileUiFormat.ERROR_UNREACHABLE, "No route to host");
        expectError(BrowserProfileUiFormat.ERROR_AUTH, "SOCKS5 authentication rejected");
        expectError(BrowserProfileUiFormat.ERROR_AUTH, "Unsupported SOCKS5 auth method: 255");
        expectError(BrowserProfileUiFormat.ERROR_AUTH, "SOCKS5 credentials exceed 255 bytes");
        expectError(BrowserProfileUiFormat.ERROR_AUTH, "HTTP/1.1 407 Proxy Authentication");
        expectError(BrowserProfileUiFormat.ERROR_PROTOCOL, "Invalid SOCKS5 version: 4");
        expectError(BrowserProfileUiFormat.ERROR_CORE_UNAVAILABLE,
                "Embedded sing-box core is unavailable on this device ABI");
        expectError(BrowserProfileUiFormat.ERROR_CORE_UNAVAILABLE,
                "java.lang.UnsatisfiedLinkError: dlopen failed: libgojni.so");
        expectError(BrowserProfileUiFormat.ERROR_INVALID_CONFIG, "Invalid sing-box config: x");
        expectError(BrowserProfileUiFormat.ERROR_INVALID_CONFIG, "Unsupported URI or JSON");
        expectError(BrowserProfileUiFormat.ERROR_INVALID_CONFIG,
                "Unsupported sing-box URI or outbound JSON");
        expectError(BrowserProfileUiFormat.ERROR_INVALID_CONFIG, "Failed to build sing-box JSON");
        expectError(BrowserProfileUiFormat.ERROR_INVALID_CONFIG, "No valid sing-box profiles");
        expectError(BrowserProfileUiFormat.ERROR_GENERIC, "Unexpected EOF during SOCKS5 handshake");
        // Host names containing keywords must not change the errno-based classification.
        expectError(BrowserProfileUiFormat.ERROR_REFUSED,
                "failed to connect to auth.example.com/203.0.113.9 (port 1080) after 5000ms:"
                        + " isConnected failed: ECONNREFUSED (Connection refused)");
        expectError(BrowserProfileUiFormat.ERROR_DNS,
                "Unable to resolve host \"auth.password.example\": No address associated");
        expectError(BrowserProfileUiFormat.ERROR_TIMEOUT,
                "failed to connect to refused.example/203.0.113.9 (port 1080) after 5000ms:"
                        + " ETIMEDOUT");
        expectError(BrowserProfileUiFormat.ERROR_UNREACHABLE,
                "failed to connect to timeout.example/203.0.113.9: EHOSTUNREACH");
    }

    private static void testShortDetail() {
        checkEq("", BrowserProfileUiFormat.shortDetail(null), "null detail");
        String raw = "failed to connect to /203.0.113.9 (port 1080) from /192.168.1.20 (port 40000)"
                + " after 5000ms: isConnected failed: ECONNREFUSED (Connection refused)\n"
                + "\tat java.net.Socket.connect(Socket.java:1)";
        String s = BrowserProfileUiFormat.shortDetail(raw);
        check(!s.contains("192.168.1.20"), "local LAN address stripped: " + s);
        check(!s.contains("from "), "local endpoint clause stripped: " + s);
        check(s.contains("203.0.113.9 (port 1080)"), "remote endpoint kept: " + s);
        check(!s.contains("/203"), "leading slash removed: " + s);
        check(!s.contains("Socket.java"), "stack trace dropped: " + s);
        StringBuilder longText = new StringBuilder();
        for (int i = 0; i < 50; i++) longText.append("word").append(i).append(' ');
        String cut = BrowserProfileUiFormat.shortDetail(longText.toString());
        check(cut.length() <= 120, "truncated to 120: " + cut.length());
        check(cut.endsWith("…"), "ellipsis appended");
        checkEq("a b c", BrowserProfileUiFormat.shortDetail("  a\t b   c  "), "whitespace collapsed");
    }

    private static void testShortDetailProperties() {
        Random rnd = new Random(0x7157A11L);
        String alphabet = "ab /:()\n\t0123456789.ECONNREFUSEDfrom port";
        for (int i = 0; i < 500; i++) {
            int len = rnd.nextInt(400);
            StringBuilder sb = new StringBuilder();
            for (int j = 0; j < len; j++) sb.append(alphabet.charAt(rnd.nextInt(alphabet.length())));
            String in = sb.toString();
            String out = BrowserProfileUiFormat.shortDetail(in);
            check(out.length() <= 120, "random detail length bound");
            check(out.indexOf('\n') < 0 && out.indexOf('\t') < 0, "random detail single line");
            check(out.equals(out.trim()), "random detail trimmed");
            check(BrowserProfileUiFormat.shortDetail(out).length() <= out.length(),
                    "shortDetail never grows");
            int code = BrowserProfileUiFormat.classifyError(in);
            check(code >= BrowserProfileUiFormat.ERROR_TIMEOUT
                            && code <= BrowserProfileUiFormat.ERROR_GENERIC,
                    "random classify stays in error range");
        }
    }

    private static void testEndpointAndProtocol() {
        checkEq("proxy.example:1080", BrowserProfileUiFormat.endpoint(" proxy.example ", 1080),
                "hostname endpoint");
        checkEq("[2001:db8::1]:443", BrowserProfileUiFormat.endpoint("2001:db8::1", 443), "ipv6");
        checkEq("[2001:db8::1]:443", BrowserProfileUiFormat.endpoint("[2001:db8::1]", 443),
                "bracketed ipv6 kept");
        checkEq("", BrowserProfileUiFormat.endpoint("h", 0), "port 0");
        checkEq("", BrowserProfileUiFormat.endpoint("h", 65536), "port too big");
        checkEq("h:65535", BrowserProfileUiFormat.endpoint("h", 65535), "max port");
        checkEq("", BrowserProfileUiFormat.endpoint(null, 80), "null host");
        checkEq("", BrowserProfileUiFormat.endpoint("  ", 80), "blank host");
        checkEq("VLESS", BrowserProfileUiFormat.protocolDisplayName("vless"), "vless");
        checkEq("VMess", BrowserProfileUiFormat.protocolDisplayName("VMESS"), "vmess");
        checkEq("Shadowsocks", BrowserProfileUiFormat.protocolDisplayName("ss"), "ss");
        checkEq("Hysteria2", BrowserProfileUiFormat.protocolDisplayName("hy2"), "hy2");
        checkEq("TUIC", BrowserProfileUiFormat.protocolDisplayName("tuic"), "tuic");
        checkEq("Trojan", BrowserProfileUiFormat.protocolDisplayName("trojan"), "trojan");
        checkEq("SOCKS5", BrowserProfileUiFormat.protocolDisplayName("socks"), "socks");
        checkEq("HTTP", BrowserProfileUiFormat.protocolDisplayName("http"), "http");
        checkEq("sing-box", BrowserProfileUiFormat.protocolDisplayName(null), "null protocol");
        checkEq("wireguard", BrowserProfileUiFormat.protocolDisplayName("WireGuard"), "unknown");
        checkEq("VLESS · example.com:443",
                BrowserProfileUiFormat.outboundSummary("vless", "example.com", 443), "summary");
        checkEq("Trojan", BrowserProfileUiFormat.outboundSummary("trojan", "", 443),
                "summary without endpoint");
    }

    private static void testSingBoxInputKind() {
        checkEq(BrowserProfileUiFormat.SINGBOX_INPUT_JSON,
                BrowserProfileUiFormat.detectSingBoxInputKind("  {\"type\":\"vless\"}"), "json");
        checkEq(BrowserProfileUiFormat.SINGBOX_INPUT_LINK,
                BrowserProfileUiFormat.detectSingBoxInputKind("vless://id@h:443"), "link");
        checkEq(BrowserProfileUiFormat.SINGBOX_INPUT_LINK,
                BrowserProfileUiFormat.detectSingBoxInputKind(null), "null");
        checkEq(BrowserProfileUiFormat.SINGBOX_INPUT_LINK,
                BrowserProfileUiFormat.detectSingBoxInputKind(""), "empty");
    }

    private static void testPresetDescriptors() {
        checkEq("Pixel 9 · Android 15",
                BrowserProfileUiFormat.presetDeviceName("US (Pixel 9 · Android 15)", "x", "1"),
                "label tail");
        checkEq("Pixel 7a · Android 14",
                BrowserProfileUiFormat.presetDeviceName("no parens", "Pixel 7a", "14"),
                "model fallback");
        checkEq("Android 14", BrowserProfileUiFormat.presetDeviceName(null, null, "14"), "no model");
        checkEq("Pixel", BrowserProfileUiFormat.presetDeviceName(null, "Pixel", ""), "no version");
        checkEq("en-US · America/New_York · 412×915",
                BrowserProfileUiFormat.presetLocaleLine("en-US", "America/New_York", 412, 915),
                "locale line");
        checkEq("vi-VN", BrowserProfileUiFormat.presetLocaleLine(" vi-VN ", null, 0, 915),
                "locale line skips missing parts");
        checkEq("8", BrowserProfileUiFormat.formatMemoryGb(8f), "8 GB");
        checkEq("0.5", BrowserProfileUiFormat.formatMemoryGb(0.5f), "0.5 GB");
        checkEq("12", BrowserProfileUiFormat.formatMemoryGb(12.0f), "12 GB");
        for (BrowserProfileFingerprintConfig.Preset p : BrowserProfileFingerprintConfig.getPresets()) {
            String name = BrowserProfileUiFormat.presetDeviceName(p.label, p.model, p.platformVersion);
            check(!name.trim().isEmpty(), "preset device name not empty: " + p.id);
            String line = BrowserProfileUiFormat.presetLocaleLine(
                    p.shortTag, p.timezone, p.screenWidth, p.screenHeight);
            check(line.contains(p.timezone), "preset locale line has timezone: " + p.id);
            check(line.contains("×"), "preset locale line has screen size: " + p.id);
        }
    }

    public static void main(String[] args) {
        testClassifySuccess();
        testClassifyErrors();
        testShortDetail();
        testShortDetailProperties();
        testEndpointAndProtocol();
        testSingBoxInputKind();
        testPresetDescriptors();
        System.out.println("ALL_UI_FORMAT_TESTS_PASSED (" + sAssertions + " assertions)");
    }
}
