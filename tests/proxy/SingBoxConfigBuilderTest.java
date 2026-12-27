// Copyright 2026 The Chromium Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package org.chromium.chrome.browser.profiles;

import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;

/** Standalone JVM unit tests for SingBoxConfigBuilder and TYPE_SINGBOX configs. */
public final class SingBoxConfigBuilderTest {
    private static int sPassed;

    private static void check(boolean cond, String msg) {
        if (!cond) throw new AssertionError("FAIL: " + msg);
        sPassed++;
    }

    private static void checkEq(Object expected, Object actual, String msg) {
        if ((expected == null && actual != null)
                || (expected != null && !expected.equals(actual))) {
            throw new AssertionError(
                    "FAIL: " + msg + " expected=" + expected + " actual=" + actual);
        }
        sPassed++;
    }

    private static void testUriSchemesAndJson() {
        // 1. VLESS + Reality + uTLS + flow
        String vless =
                "vless://11111111-2222-3333-4444-555555555555@edge.example.com:443"
                        + "?security=reality&sni=www.cloudflare.com&fp=chrome"
                        + "&pbk=PUBKEY123&sid=abcd&flow=xtls-rprx-vision#US1";
        SingBoxConfigBuilder.ParsedOutbound pVless =
                SingBoxConfigBuilder.parseOutbound(vless, "out-A");
        check(pVless != null, "vless parsed");
        checkEq("vless", pVless.protocol, "vless protocol");
        checkEq("edge.example.com", pVless.server, "vless host");
        checkEq(443, pVless.serverPort, "vless port");
        check(pVless.outboundJson.contains("\"reality\":{\"enabled\":true"), "reality block");
        check(pVless.outboundJson.contains("\"fingerprint\":\"chrome\""), "utls fp");
        check(pVless.outboundJson.contains("\"flow\":\"xtls-rprx-vision\""), "vless flow");
        check(!pVless.safeSummary().contains("11111111"), "vless summary redacts UUID");

        // 2. VMess (base64 v2rayN JSON) — test quoted & unquoted aid + default (Codex R4 #2)
        String vmessJson =
                "{\"v\":\"2\",\"add\":\"vm.example.com\",\"port\":\"8443\","
                        + "\"id\":\"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee\",\"aid\":\"0\","
                        + "\"net\":\"ws\",\"path\":\"/ws\",\"host\":\"cdn.example.com\","
                        + "\"tls\":\"tls\",\"sni\":\"vm.example.com\"}";
        String vmessUri =
                "vmess://"
                        + Base64.getEncoder()
                                .encodeToString(vmessJson.getBytes(StandardCharsets.UTF_8));
        SingBoxConfigBuilder.ParsedOutbound pVmess =
                SingBoxConfigBuilder.parseOutbound(vmessUri, "out-B");
        check(pVmess != null, "vmess parsed");
        checkEq("vmess", pVmess.protocol, "vmess protocol");
        checkEq(8443, pVmess.serverPort, "vmess port");
        check(pVmess.outboundJson.contains("\"alter_id\":0"), "vmess quoted aid=0");
        check(pVmess.outboundJson.contains("\"type\":\"ws\""), "vmess ws transport");
        check(!pVmess.safeSummary().contains("aaaaaaaa"), "vmess summary redacts UUID");

        String vmessQuotedAid =
                "{\"v\":\"2\",\"add\":\"vm.example.com\",\"port\":\"8443\","
                        + "\"id\":\"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee\",\"aid\":\"64\"}";
        SingBoxConfigBuilder.ParsedOutbound pVmessQuotedAid =
                SingBoxConfigBuilder.parseOutbound(
                        "vmess://"
                                + Base64.getEncoder()
                                        .encodeToString(
                                                vmessQuotedAid.getBytes(StandardCharsets.UTF_8)),
                        "out-B2");
        check(pVmessQuotedAid != null, "vmess quoted aid=64 parsed");
        check(pVmessQuotedAid.outboundJson.contains("\"alter_id\":64"), "vmess quoted aid=64 -> 64");

        String vmessNumAid =
                "{\"v\":\"2\",\"add\":\"vm.example.com\",\"port\":8443,"
                        + "\"id\":\"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee\",\"aid\":64}";
        SingBoxConfigBuilder.ParsedOutbound pVmessNumAid =
                SingBoxConfigBuilder.parseOutbound(
                        "vmess://"
                                + Base64.getEncoder()
                                        .encodeToString(
                                                vmessNumAid.getBytes(StandardCharsets.UTF_8)),
                        "out-B3");
        check(pVmessNumAid != null, "vmess numeric aid=64 parsed");
        check(pVmessNumAid.outboundJson.contains("\"alter_id\":64"), "vmess numeric aid=64 -> 64");

        String vmessMissingAid =
                "{\"v\":\"2\",\"add\":\"vm.example.com\",\"port\":8443,"
                        + "\"id\":\"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee\"}";
        SingBoxConfigBuilder.ParsedOutbound pVmessNoAid =
                SingBoxConfigBuilder.parseOutbound(
                        "vmess://"
                                + Base64.getEncoder()
                                        .encodeToString(
                                                vmessMissingAid.getBytes(StandardCharsets.UTF_8)),
                        "out-B4");
        check(pVmessNoAid != null, "vmess missing aid parsed");
        check(pVmessNoAid.outboundJson.contains("\"alter_id\":0"), "vmess missing aid -> default 0");

        // 3. Trojan + WS and VLESS/Trojan + HTTPUpgrade host placement (Codex R6 #3)
        String trojan =
                "trojan://topsecretpass@tr.example.com:443?sni=tr.example.com&type=ws&path=/tr&host=cdn.tr.example";
        SingBoxConfigBuilder.ParsedOutbound pTrojan =
                SingBoxConfigBuilder.parseOutbound(trojan, "out-C");
        check(pTrojan != null, "trojan parsed");
        checkEq("trojan", pTrojan.protocol, "trojan protocol");
        check(pTrojan.outboundJson.contains("\"password\":\"topsecretpass\""), "trojan pass");
        check(
                pTrojan.outboundJson.contains("\"headers\":{\"Host\":\"cdn.tr.example\"}"),
                "ws transport keeps headers.Host");
        check(!pTrojan.safeSummary().contains("topsecretpass"), "trojan summary redacts pass");

        String vlessHttpUpgrade =
                "vless://11111111-2222-3333-4444-555555555555@edge.example.com:443"
                        + "?security=tls&type=httpupgrade&path=/up&host=virtual.example";
        SingBoxConfigBuilder.ParsedOutbound pVlessHu =
                SingBoxConfigBuilder.parseOutbound(vlessHttpUpgrade, "out-Hu1");
        check(pVlessHu != null, "vless httpupgrade parsed");
        check(
                pVlessHu.outboundJson.contains(
                        "\"transport\":{\"type\":\"httpupgrade\",\"path\":\"/up\",\"host\":\"virtual.example\"}"),
                "httpupgrade emits transport.host (not headers.Host)");
        check(
                !pVlessHu.outboundJson.contains("\"headers\":{\"Host\""),
                "httpupgrade does not emit headers.Host");

        String trojanHttpUpgrade =
                "trojan://topsecretpass@tr.example.com:443?type=httpupgrade&path=/thu&host=vh.example";
        SingBoxConfigBuilder.ParsedOutbound pTrojanHu =
                SingBoxConfigBuilder.parseOutbound(trojanHttpUpgrade, "out-Hu2");
        check(pTrojanHu != null, "trojan httpupgrade parsed");
        check(
                pTrojanHu.outboundJson.contains(
                        "\"transport\":{\"type\":\"httpupgrade\",\"path\":\"/thu\",\"host\":\"vh.example\"}"),
                "trojan httpupgrade emits transport.host");

        // 3b. V2Ray HTTP transport & strict rejection of unsupported transport types (Codex R14)
        String vlessHttp =
                "vless://11111111-2222-3333-4444-555555555555@edge.example.com:443"
                        + "?security=tls&type=http&path=%2Ftunnel&host=virtual.example";
        SingBoxConfigBuilder.ParsedOutbound pVlessHttp =
                SingBoxConfigBuilder.parseOutbound(vlessHttp, "out-Http1");
        check(pVlessHttp != null, "vless http transport parsed");
        check(
                pVlessHttp.outboundJson.contains(
                        "\"transport\":{\"type\":\"http\",\"path\":\"/tunnel\",\"host\":[\"virtual.example\"]}"),
                "vless http emits transport.type=http with path and host array");

        String trojanHttpMulti =
                "trojan://topsecretpass@tr.example.com:443?type=http&path=%2Fh2&host=a.example,b.example";
        SingBoxConfigBuilder.ParsedOutbound pTrojanHttp =
                SingBoxConfigBuilder.parseOutbound(trojanHttpMulti, "out-Http2");
        check(pTrojanHttp != null, "trojan http multi-host parsed");
        check(
                pTrojanHttp.outboundJson.contains(
                        "\"transport\":{\"type\":\"http\",\"path\":\"/h2\",\"host\":[\"a.example\",\"b.example\"]}"),
                "trojan http splits comma-separated hosts into array");

        SingBoxConfigBuilder.ParsedOutbound pVlessTcp =
                SingBoxConfigBuilder.parseOutbound(
                        "vless://11111111-2222-3333-4444-555555555555@edge.example.com:443?type=tcp",
                        "out-Tcp");
        check(pVlessTcp != null && !pVlessTcp.outboundJson.contains("\"transport\""), "vless type=tcp omits transport");

        SingBoxConfigBuilder.ParsedOutbound pTrojanNone =
                SingBoxConfigBuilder.parseOutbound(
                        "trojan://topsecretpass@tr.example.com:443?type=none", "out-None");
        check(pTrojanNone != null && !pTrojanNone.outboundJson.contains("\"transport\""), "trojan type=none omits transport");

        check(
                SingBoxConfigBuilder.parseOutbound(
                                "vless://11111111-2222-3333-4444-555555555555@edge.example.com:443?type=kcp",
                                "out-Bad1")
                        == null,
                "vless unsupported type=kcp rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "vless://11111111-2222-3333-4444-555555555555@edge.example.com:443?type=quic",
                                "out-Bad2")
                        == null,
                "vless unsupported type=quic rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "trojan://topsecretpass@tr.example.com:443?type=xhttp&path=%2Fx",
                                "out-Bad3")
                        == null,
                "trojan unsupported type=xhttp rejected");
        String vmessBadNet =
                "{\"v\":\"2\",\"add\":\"vm.example.com\",\"port\":443,"
                        + "\"id\":\"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee\",\"net\":\"kcp\"}";
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "vmess://"
                                        + Base64.getEncoder()
                                                .encodeToString(
                                                        vmessBadNet.getBytes(StandardCharsets.UTF_8)),
                                "out-Bad4")
                        == null,
                "vmess unsupported net=kcp rejected");

        // 4. Shadowsocks (SIP002 base64 userinfo + SIP002 plugin support, Codex R13)
        String ssUser =
                Base64.getEncoder()
                        .encodeToString(
                                "2022-blake3-aes-128-gcm:ssSecretKey"
                                        .getBytes(StandardCharsets.UTF_8));
        SingBoxConfigBuilder.ParsedOutbound pSs =
                SingBoxConfigBuilder.parseOutbound("ss://" + ssUser + "@ss.example.com:8388", "o1");
        check(pSs != null, "ss SIP002 parsed");
        checkEq("shadowsocks", pSs.protocol, "ss protocol");
        check(pSs.outboundJson.contains("\"method\":\"2022-blake3-aes-128-gcm\""), "ss method");
        check(!pSs.outboundJson.contains("\"plugin\""), "plain ss omits plugin field");
        check(!pSs.safeSummary().contains("ssSecretKey"), "ss summary redacts key");

        SingBoxConfigBuilder.ParsedOutbound pSsObfs =
                SingBoxConfigBuilder.parseOutbound(
                        "ss://" + ssUser + "@ss.example.com:8388/?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Dcdn.example.com",
                        "o1-obfs");
        check(pSsObfs != null, "ss SIP002 obfs-local plugin parsed");
        check(pSsObfs.outboundJson.contains("\"plugin\":\"obfs-local\""), "ss emits plugin=obfs-local");
        check(
                pSsObfs.outboundJson.contains("\"plugin_opts\":\"obfs=http;obfs-host=cdn.example.com\""),
                "ss emits decoded plugin_opts");

        SingBoxConfigBuilder.ParsedOutbound pSsSimpleObfs =
                SingBoxConfigBuilder.parseOutbound(
                        "ss://" + ssUser + "@ss.example.com:8388?plugin=simple-obfs%3Bobfs%3Dtls",
                        "o1-sobfs");
        check(pSsSimpleObfs != null, "ss SIP002 simple-obfs alias parsed");
        check(
                pSsSimpleObfs.outboundJson.contains("\"plugin\":\"obfs-local\"")
                        && pSsSimpleObfs.outboundJson.contains("\"plugin_opts\":\"obfs=tls\""),
                "ss normalizes simple-obfs to obfs-local");

        SingBoxConfigBuilder.ParsedOutbound pSsV2ray =
                SingBoxConfigBuilder.parseOutbound(
                        "ss://" + ssUser + "@ss.example.com:8388?plugin=v2ray-plugin%3Btls%3Bhost%3Dv.example.com",
                        "o1-v2ray");
        check(pSsV2ray != null, "ss SIP002 v2ray-plugin parsed");
        check(
                pSsV2ray.outboundJson.contains("\"plugin\":\"v2ray-plugin\"")
                        && pSsV2ray.outboundJson.contains("\"plugin_opts\":\"tls;host=v.example.com\""),
                "ss emits v2ray-plugin and opts");

        SingBoxConfigBuilder.ParsedOutbound pSsBarePlugin =
                SingBoxConfigBuilder.parseOutbound(
                        "ss://" + ssUser + "@ss.example.com:8388?plugin=v2ray-plugin",
                        "o1-bare");
        check(pSsBarePlugin != null, "ss SIP002 bare plugin without opts parsed");
        check(
                pSsBarePlugin.outboundJson.contains("\"plugin\":\"v2ray-plugin\"")
                        && !pSsBarePlugin.outboundJson.contains("\"plugin_opts\""),
                "ss bare plugin omits empty plugin_opts");

        check(
                SingBoxConfigBuilder.parseOutbound(
                                "ss://" + ssUser + "@ss.example.com:8388?plugin=kcptun%3Bmode%3Dfast",
                                "o1-bad1")
                        == null,
                "ss unsupported plugin kcptun rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "ss://" + ssUser + "@ss.example.com:8388?plugin=shadow-tls%3Bv3",
                                "o1-bad2")
                        == null,
                "ss unsupported plugin shadow-tls rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "ss://" + ssUser + "@ss.example.com:8388?plugin=",
                                "o1-bad3")
                        == null,
                "ss empty plugin query rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "ss://" + ssUser + "@ss.example.com:8388?plugin=%3Bobfs%3Dhttp",
                                "o1-bad4")
                        == null,
                "ss missing plugin name before semicolon rejected");

        // 5. Hysteria2 (hy2://) + obfs + omitted port defaults to 443 (Codex R8 #1)
        String hy2 =
                "hy2://hyPass99@hy.example.com:443?sni=hy.example.com&obfs=salamander"
                        + "&obfs-password=obfsKey&insecure=1";
        SingBoxConfigBuilder.ParsedOutbound pHy2 = SingBoxConfigBuilder.parseOutbound(hy2, "o2");
        check(pHy2 != null, "hy2 parsed");
        checkEq("hysteria2", pHy2.protocol, "hy2 protocol");
        checkEq(443, pHy2.serverPort, "hy2 explicit 443");
        check(pHy2.outboundJson.contains("\"type\":\"salamander\""), "hy2 obfs");
        check(!pHy2.safeSummary().contains("hyPass99"), "hy2 summary redacts pass");

        SingBoxConfigBuilder.ParsedOutbound pHy2DefaultPort =
                SingBoxConfigBuilder.parseOutbound("hy2://hyPass99@hy.example.com/", "o2b");
        SingBoxConfigBuilder.ParsedOutbound pHy2Explicit443 =
                SingBoxConfigBuilder.parseOutbound("hy2://hyPass99@hy.example.com:443/", "o2b");
        check(pHy2DefaultPort != null, "hy2 without port accepted");
        checkEq(443, pHy2DefaultPort.serverPort, "hy2 omitted port defaults to 443");
        checkEq(
                pHy2Explicit443.outboundJson,
                pHy2DefaultPort.outboundJson,
                "hy2 omitted port matches explicit :443");

        // 5b. Hysteria2 pinSHA256 must be rejected (sing-box v1.12.22 has no cert pin field, Codex R18 P1)
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "hy2://hyPass99@hy.example.com:443?insecure=1&pinSHA256=47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=",
                                "o2-pin-b64")
                        == null,
                "hy2 with base64 pinSHA256 + insecure=1 rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "hysteria2://hyPass99@hy.example.com:443?pinSHA256=AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99",
                                "o2-pin-hex")
                        == null,
                "hy2 with hex pinSHA256 rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "hy2://hyPass99@hy.example.com:443?pinsha256=invalid",
                                "o2-pin-bad")
                        == null,
                "hy2 with lowercase/malformed pinsha256 rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "hy2://hyPass99@hy.example.com:443?pinSHA256=",
                                "o2-pin-empty")
                        == null,
                "hy2 with empty pinSHA256 rejected");
        SingBoxConfigBuilder.ParsedOutbound pHy2CustomPort =
                SingBoxConfigBuilder.parseOutbound("hysteria2://hyPass99@hy.example.com:8443/", "o2c");
        check(pHy2CustomPort != null && pHy2CustomPort.serverPort == 8443, "hy2 custom port kept");

        // 6. TUIC
        String tuic =
                "tuic://11111111-1111-1111-1111-111111111111:tuicPass@tuic.example.com:443"
                        + "?congestion_control=bbr&alpn=h3&udp_relay_mode=native";
        SingBoxConfigBuilder.ParsedOutbound pTuic = SingBoxConfigBuilder.parseOutbound(tuic, "o3");
        check(pTuic != null, "tuic parsed");
        checkEq("tuic", pTuic.protocol, "tuic protocol");
        check(pTuic.outboundJson.contains("\"congestion_control\":\"bbr\""), "tuic bbr");

        // 7. SOCKS5 with auth — both URI percent-encoded AND Base64 literal (Codex R5 #1)
        SingBoxConfigBuilder.ParsedOutbound pSocks =
                SingBoxConfigBuilder.parseOutbound("socks5://gamma:pass3@127.0.0.1:18083", "o4");
        check(pSocks != null, "socks5 parsed");
        checkEq("socks", pSocks.protocol, "socks5 protocol");
        check(pSocks.outboundJson.contains("\"username\":\"gamma\""), "socks user");
        check(pSocks.outboundJson.contains("\"password\":\"pass3\""), "socks pass");
        check(!pSocks.safeSummary().contains("pass3"), "socks summary redacts pass");

        // Base64 user:pass%20word -> literal %20 MUST be preserved (no double percent-decode)
        String b64LiteralPct =
                Base64.getEncoder()
                        .encodeToString("user:pass%20word".getBytes(StandardCharsets.UTF_8));
        SingBoxConfigBuilder.ParsedOutbound pSocksB64 =
                SingBoxConfigBuilder.parseOutbound(
                        "socks://" + b64LiteralPct + "@127.0.0.1:1080", "o4b");
        check(pSocksB64 != null, "socks base64 parsed");
        check(pSocksB64.outboundJson.contains("\"username\":\"user\""), "socks b64 user");
        check(
                pSocksB64.outboundJson.contains("\"password\":\"pass%20word\""),
                "socks b64 keeps literal %20 without double percent-decode");

        // Base64 with percent-encoded padding (%3D%3D) also keeps decoded %20 literal
        SingBoxConfigBuilder.ParsedOutbound pSocksB64Pad =
                SingBoxConfigBuilder.parseOutbound(
                        "socks://" + b64LiteralPct.replace("=", "%3D") + "@127.0.0.1:1080", "o4c");
        check(pSocksB64Pad != null, "socks base64 %3D padding parsed");
        check(
                pSocksB64Pad.outboundJson.contains("\"password\":\"pass%20word\""),
                "socks b64 %3D padding keeps literal %20");

        // Regular URI percent-encoded userinfo decodes %20 -> space
        SingBoxConfigBuilder.ParsedOutbound pSocksUriPct =
                SingBoxConfigBuilder.parseOutbound("socks5://user:pass%20word@127.0.0.1:1080", "o4d");
        check(pSocksUriPct != null, "socks uri percent-encoded parsed");
        check(
                pSocksUriPct.outboundJson.contains("\"password\":\"pass word\""),
                "socks uri percent-encoded decodes %20 to space");

        // Percent-encoded colon (%3A) + %20 in URI userinfo
        SingBoxConfigBuilder.ParsedOutbound pSocksPctColon =
                SingBoxConfigBuilder.parseOutbound("socks5://user%3Apass%20word@127.0.0.1:1080", "o4e");
        check(pSocksPctColon != null, "socks uri %3A userinfo parsed");
        check(pSocksPctColon.outboundJson.contains("\"username\":\"user\""), "socks %3A user");
        check(
                pSocksPctColon.outboundJson.contains("\"password\":\"pass word\""),
                "socks %3A decodes %20");

        // 8. HTTP with auth
        SingBoxConfigBuilder.ParsedOutbound pHttp =
                SingBoxConfigBuilder.parseOutbound("http://beta:pass2@127.0.0.1:18082", "o5");
        check(pHttp != null, "http parsed");
        checkEq("http", pHttp.protocol, "http protocol");
        check(pHttp.outboundJson.contains("\"username\":\"beta\""), "http user");

        // 9. Raw JSON outbound rewrites tag cleanly regardless of field position (Codex R2 #2)
        String[] rawCases = {
            // Tag in middle
            "{\"type\":\"socks\",\"tag\":\"old\",\"server\":\"127.0.0.1\",\"server_port\":18081}",
            // Tag at start
            "{\"tag\":\"old\",\"type\":\"socks\",\"server\":\"127.0.0.1\",\"server_port\":18081}",
            // Tag at end (previously left trailing comma ,})
            "{\"type\":\"socks\",\"server\":\"127.0.0.1\",\"server_port\":18081,\"tag\":\"old\"}",
            // Tag absent
            "{\"type\":\"socks\",\"server\":\"127.0.0.1\",\"server_port\":18081}",
            // Tag with spaces around colon and nested object containing its own "tag"
            "{\"type\":\"socks\",\"server\":\"127.0.0.1\",\"server_port\":18081,"
                    + "\"nested\":{\"tag\":\"keep-nested\"},\"tag\" : \"old\" }"
        };
        for (int i = 0; i < rawCases.length; i++) {
            SingBoxConfigBuilder.ParsedOutbound pRaw =
                    SingBoxConfigBuilder.parseOutbound(rawCases[i], "out-Custom");
            check(pRaw != null, "raw json case " + i + " parsed");
            check(pRaw.outboundJson.contains("\"tag\":\"out-Custom\""), "case " + i + " new tag");
            check(!pRaw.outboundJson.contains("\"tag\":\"old\""), "case " + i + " old tag removed");
            check(!pRaw.outboundJson.contains(",}"), "case " + i + " no trailing comma");
            check(!pRaw.outboundJson.contains(",,"), "case " + i + " no double comma");
            if (i == 4) {
                check(
                        pRaw.outboundJson.contains("\"tag\":\"keep-nested\""),
                        "nested tag preserved");
            }
        }
        // Tag as only other field beside type (start or end)
        SingBoxConfigBuilder.ParsedOutbound pDirEnd =
                SingBoxConfigBuilder.parseOutbound("{\"type\":\"direct\",\"tag\":\"old\"}", "o-d1");
        check(pDirEnd != null && !pDirEnd.outboundJson.contains(",}"), "direct tag at end valid");
        check(pDirEnd.outboundJson.contains("\"tag\":\"o-d1\""), "direct tag at end rewritten");
        SingBoxConfigBuilder.ParsedOutbound pDirStart =
                SingBoxConfigBuilder.parseOutbound("{\"tag\":\"old\",\"type\":\"direct\"}", "o-d2");
        check(pDirStart != null && !pDirStart.outboundJson.contains(",}"), "direct tag start ok");
        // Tag as literally the only field (still rejected because type is required)
        check(
                SingBoxConfigBuilder.parseOutbound("{\"tag\":\"only\"}", "o-only") == null,
                "tag-only JSON without type rejected");

        // 9b. Top-level JSON field extraction with nested objects/strings before "type" (Codex R3 #1)
        String transportBeforeType =
                "{\"transport\":{\"type\":\"ws\",\"path\":\"/\"},"
                        + "\"type\":\"vless\",\"server\":\"edge.example.com\",\"server_port\":443,"
                        + "\"uuid\":\"11111111-2222-3333-4444-555555555555\"}";
        SingBoxConfigBuilder.ParsedOutbound pTbt =
                SingBoxConfigBuilder.parseOutbound(transportBeforeType, "out-Tbt");
        check(pTbt != null, "transport-before-type vless accepted");
        checkEq("vless", pTbt.protocol, "transport-before-type protocol is vless");
        checkEq("edge.example.com", pTbt.server, "transport-before-type server");
        checkEq(443, pTbt.serverPort, "transport-before-type port");
        check(pTbt.outboundJson.contains("\"transport\":{\"type\":\"ws\",\"path\":\"/\"}"), "transport preserved");

        String fakeTypeInString =
                "{\"server\":\"x.example.com\",\"server_port\":443,"
                        + "\"uuid\":\"11111111-2222-3333-4444-555555555555\","
                        + "\"path\":\"{\\\"type\\\":\\\"ws\\\"}\",\"type\":\"vless\"}";
        SingBoxConfigBuilder.ParsedOutbound pFakeStr =
                SingBoxConfigBuilder.parseOutbound(fakeTypeInString, "out-FakeStr");
        check(pFakeStr != null, "fake type inside escaped string accepted");
        checkEq("vless", pFakeStr.protocol, "fake type in string ignored");

        String deepNested =
                "{\"tls\":{\"enabled\":true,\"utls\":{\"enabled\":true,\"fingerprint\":\"chrome\","
                        + "\"extra\":{\"type\":\"bogus\",\"server\":\"bad\",\"server_port\":9999,\"tag\":\"inner\"}}},"
                        + "\"transport\":{\"type\":\"grpc\",\"service_name\":\"svc\"},"
                        + "\"server\":\"deep.example.com\",\"server_port\":8443,"
                        + "\"uuid\":\"11111111-2222-3333-4444-555555555555\","
                        + "\"type\":\"vless\",\"tag\":\"old\"}";
        SingBoxConfigBuilder.ParsedOutbound pDeep =
                SingBoxConfigBuilder.parseOutbound(deepNested, "out-Deep");
        check(pDeep != null, "deeply nested JSON with tag at end accepted");
        checkEq("vless", pDeep.protocol, "deep nested top-level type");
        checkEq("deep.example.com", pDeep.server, "deep nested top-level server");
        checkEq(8443, pDeep.serverPort, "deep nested top-level server_port");
        check(pDeep.outboundJson.contains("\"tag\":\"out-Deep\""), "deep nested top-level tag rewritten");
        check(pDeep.outboundJson.contains("\"tag\":\"inner\""), "deep nested inner tag preserved");
        check(!pDeep.outboundJson.contains(",}"), "deep nested no trailing comma");

        // Nested "type":"vless" without top-level "type" MUST be rejected
        String nestedOnlyType =
                "{\"transport\":{\"type\":\"vless\"},\"server\":\"x.example.com\","
                        + "\"server_port\":443,\"uuid\":\"11111111-2222-3333-4444-555555555555\"}";
        check(
                SingBoxConfigBuilder.parseOutbound(nestedOnlyType, "x") == null,
                "nested-only type without top-level type rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "{\"type\":\"selector\",\"meta\":{\"outbounds\":[\"a\"]}}", "x")
                        == null,
                "selector with nested-only outbounds rejected");

        // 10. Invalid & unregistered raw JSON outbound configs + invalid UUIDs rejected
        check(SingBoxConfigBuilder.parseOutbound("", "x") == null, "empty rejected");
        check(SingBoxConfigBuilder.parseOutbound("ftp://1.2.3.4:21", "x") == null, "ftp rejected");
        check(
                SingBoxConfigBuilder.parseOutbound("vless://not-a-uuid@example.com:443", "x")
                        == null,
                "vless non-UUID rejected");
        check(
                SingBoxConfigBuilder.parseOutbound("tuic://not-a-uuid:pass@example.com:443", "x")
                        == null,
                "tuic non-UUID rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "{\"type\":\"vless\",\"server\":\"example.com\","
                                        + "\"server_port\":443,\"uuid\":\"not-a-uuid\"}",
                                "x")
                        == null,
                "raw json vless non-UUID rejected");
        check(SingBoxConfigBuilder.parseOutbound("{\"foo\":1}", "x") == null, "no type rejected");
        check(
                SingBoxConfigBuilder.parseOutbound("{\"type\":\"not-a-protocol\"}", "x") == null,
                "unregistered outbound type rejected");
        check(
                SingBoxConfigBuilder.parseOutbound("{\"type\":\"wireguard\"}", "x") == null,
                "unregistered wireguard type rejected");
        check(
                SingBoxConfigBuilder.parseOutbound("{\"type\":\"vless\"}", "x") == null,
                "server-required outbound without server/port rejected");
        check(
                SingBoxConfigBuilder.parseOutbound(
                                "{\"type\":\"socks\",\"server\":\"127.0.0.1\"}", "x")
                        == null,
                "socks without server_port rejected");
        check(
                SingBoxConfigBuilder.parseOutbound("{\"type\":\"direct\"", "x") == null,
                "unbalanced JSON rejected");
        check(
                SingBoxConfigBuilder.parseOutbound("{\"type\":\"direct\"}", "out-d") != null,
                "valid direct raw JSON accepted");
        check(
                SingBoxConfigBuilder.parseOutbound("{\"type\":\"block\"}", "out-b") != null,
                "valid block raw JSON accepted");
        check(
                SingBoxConfigBuilder.isSupportedOutboundType("vless"),
                "vless supported outbound type");
        check(
                !SingBoxConfigBuilder.isSupportedOutboundType("not-a-protocol"),
                "unknown outbound type unsupported");
        check(
                SingBoxConfigBuilder.buildSingleProfileCheckConfig("{\"type\":\"not-a-protocol\"}")
                        == null,
                "single profile check config rejects invalid outbound");
        check(
                SingBoxConfigBuilder.buildSingleProfileCheckConfig(
                                "socks5://gamma:pass3@127.0.0.1:18083")
                        != null,
                "single profile check config builds valid socks5 config");
    }

    private static void testCoreManagerFaultIsolation() {
        // Regression test (Codex finding #5): one bad/rejected profile must NOT kill healthy
        // sing-box profiles sharing the single embedded core.
        libbox.Libbox.resetForTest();
        libbox.Libbox.sRejectSubstring = "deadbeef-1111-2222-3333-444444444444";
        try {
            Map<String, BrowserProfileProxyConfig> map = new LinkedHashMap<>();
            map.put(
                    "Profile 1",
                    BrowserProfileProxyConfig.singBox("socks5://gamma:pass3@127.0.0.1:18083"));
            map.put(
                    "Profile 2",
                    BrowserProfileProxyConfig.singBox(
                            "vless://deadbeef-1111-2222-3333-444444444444@edge.example.com:443?security=tls"));
            boolean ok = SingBoxCoreManager.syncAllProfiles(map);
            check(ok, "healthy profile still starts shared core despite one broken profile");
            check(SingBoxCoreManager.isCoreRunning(), "shared core stays running");
            check(
                    libbox.Libbox.sLastStartedConfig != null
                            && libbox.Libbox.sLastStartedConfig.contains("\"tag\":\"in-Profile_1\"")
                            && !libbox.Libbox.sLastStartedConfig.contains("\"tag\":\"in-Profile_2\""),
                    "broken profile omitted (fail-closed) while healthy profile routed");
            check(
                    SingBoxCoreManager.validateSingleConfig("{\"type\":\"not-a-protocol\"}") != null,
                    "validateSingleConfig rejects unregistered type");
            check(
                    SingBoxCoreManager.validateSingleConfig(
                                    "vless://deadbeef-1111-2222-3333-444444444444@edge.example.com:443?security=tls")
                            != null,
                    "validateSingleConfig surfaces Libbox.checkConfig error");
            check(
                    SingBoxCoreManager.validateSingleConfig("socks5://gamma:pass3@127.0.0.1:18083")
                            == null,
                    "validateSingleConfig accepts valid socks5");

            // Regression test (Codex R2 #6): when Libbox.start throws on a replacement config
            // while keeping the existing core alive, SingBoxCoreManager must NOT call Libbox.stop().
            libbox.Libbox.sRejectSubstring = null;
            libbox.Libbox.sFailStartKeepRunning = true;
            int stopCountBefore = libbox.Libbox.sStopCalls;
            Map<String, BrowserProfileProxyConfig> map2 = new LinkedHashMap<>();
            map2.put(
                    "Profile 1",
                    BrowserProfileProxyConfig.singBox("socks5://gamma:pass3@127.0.0.1:18083"));
            map2.put(
                    "Profile 3",
                    BrowserProfileProxyConfig.singBox("http://beta:pass2@127.0.0.1:18082"));
            boolean ok2 = SingBoxCoreManager.syncAllProfiles(map2);
            check(ok2 == false, "failed replacement sync returns false");
            check(SingBoxCoreManager.isCoreRunning(), "healthy core preserved on failed replacement");
            checkEq(stopCountBefore, libbox.Libbox.sStopCalls, "Libbox.stop not called when core kept alive");
            libbox.Libbox.sFailStartKeepRunning = false;

            // Regression test (Codex R8 #2): QUIC/UDP protocols (hysteria2/tuic) skip TCP connect
            // probe and report config validation instead of false TCP connection-refused failures.
            check(SingBoxCoreManager.isUdpOnlyProtocol("hysteria2"), "hysteria2 is UDP-only");
            check(SingBoxCoreManager.isUdpOnlyProtocol("tuic"), "tuic is UDP-only");
            check(!SingBoxCoreManager.isUdpOnlyProtocol("vless"), "vless uses TCP probe");
            check(!SingBoxCoreManager.isUdpOnlyProtocol("trojan"), "trojan uses TCP probe");
            check(!SingBoxCoreManager.isUdpOnlyProtocol("socks"), "socks uses TCP probe");

            LocalSocks5AuthBridge.TestResult hy2Res =
                    SingBoxCoreManager.testConfig(
                            BrowserProfileProxyConfig.singBox("hy2://pw@127.0.0.1:19999/"), 500);
            check(hy2Res.ok, "hy2 testConfig succeeds without false TCP failure");
            check(
                    hy2Res.errorDetail.contains("QUIC/UDP"),
                    "hy2 testConfig explains QUIC/UDP probe skipped");

            LocalSocks5AuthBridge.TestResult tuicRes =
                    SingBoxCoreManager.testConfig(
                            BrowserProfileProxyConfig.singBox(
                                    "tuic://11111111-1111-1111-1111-111111111111:pw@127.0.0.1:19999"),
                            500);
            check(tuicRes.ok && tuicRes.errorDetail.contains("QUIC/UDP"), "tuic skips TCP probe");

            LocalSocks5AuthBridge.TestResult closedTcpRes =
                    SingBoxCoreManager.testConfig(
                            BrowserProfileProxyConfig.singBox("socks5://127.0.0.1:19999"), 500);
            check(!closedTcpRes.ok, "TCP protocol on closed port still reports failure");
        } finally {
            libbox.Libbox.resetForTest();
            SingBoxCoreManager.syncAllProfiles(new LinkedHashMap<>());
        }
    }

    private static void testPortAllocationAndMultiProfileCoreConfig() {
        Map<String, Integer> ports = new LinkedHashMap<>();
        int p1 = SingBoxConfigBuilder.allocatePort("Profile 1", ports);
        ports.put("Profile 1", p1);
        int p2 = SingBoxConfigBuilder.allocatePort("Profile 2", ports);
        ports.put("Profile 2", p2);
        int p1Again = SingBoxConfigBuilder.allocatePort("Profile 1", ports);

        check(p1 >= SingBoxConfigBuilder.PORT_RANGE_START, "p1 in range");
        check(p2 >= SingBoxConfigBuilder.PORT_RANGE_START, "p2 in range");
        check(p1 != p2, "distinct profiles get distinct loopback ports");
        checkEq(p1, p1Again, "same profile keeps stable port");

        Map<String, SingBoxConfigBuilder.ProfileSlot> slots = new LinkedHashMap<>();
        slots.put(
                "Profile 1",
                new SingBoxConfigBuilder.ProfileSlot(
                        "Profile 1", p1, "socks5://gamma:pass3@127.0.0.1:18083"));
        slots.put(
                "Profile 2",
                new SingBoxConfigBuilder.ProfileSlot(
                        "Profile 2", p2, "http://beta:pass2@127.0.0.1:18082"));

        String coreJson = SingBoxConfigBuilder.buildCoreConfig(slots);
        check(coreJson != null, "core json generated");
        check(coreJson.contains("\"tag\":\"in-Profile_1\""), "inbound 1 present");
        check(coreJson.contains("\"tag\":\"in-Profile_2\""), "inbound 2 present");
        check(coreJson.contains("\"tag\":\"out-Profile_1\""), "outbound 1 present");
        check(coreJson.contains("\"tag\":\"out-Profile_2\""), "outbound 2 present");
        check(
                coreJson.contains("\"inbound\":[\"in-Profile_1\"],\"outbound\":\"out-Profile_1\""),
                "route rule 1 maps inbound 1 -> outbound 1");
        check(
                coreJson.contains("\"inbound\":[\"in-Profile_2\"],\"outbound\":\"out-Profile_2\""),
                "route rule 2 maps inbound 2 -> outbound 2");
        check(coreJson.contains("\"detour\":\"out-Profile_1\""), "dns detour 1");
        check(coreJson.contains("\"detour\":\"out-Profile_2\""), "dns detour 2");
        check(coreJson.contains("\"final\":\"block\""), "fail-closed final block");

        // TYPE_SINGBOX config redaction & JSON round-trip
        BrowserProfileProxyConfig sbCfg =
                BrowserProfileProxyConfig.singBox("socks5://gamma:pass3@127.0.0.1:18083");
        check(sbCfg.isSingBox(), "isSingBox true");
        check(sbCfg.isEnabled(), "isEnabled true");
        checkEq("sing-box", sbCfg.getTypeLabel(), "type label");
        check(!sbCfg.toBadgeLabel().contains("pass3"), "badge never leaks sing-box password");
        check(!sbCfg.toString().contains("pass3"), "toString never leaks sing-box password");
        BrowserProfileProxyConfig restored =
                BrowserProfileProxyConfig.fromJsonString(sbCfg.toJsonString());
        checkEq(sbCfg, restored, "TYPE_SINGBOX JSON round-trip");
    }

    private static void testUnsupportedAbiFailsClosed() {
        libbox.Libbox.resetForTest();
        libbox.Libbox.sSimulateUnavailable = true;
        try {
            check(!SingBoxCoreManager.isCoreAvailable(), "isCoreAvailable false when libgojni missing");
            check(!SingBoxCoreManager.isCoreRunning(), "isCoreRunning false when libgojni missing");
            checkEq("unavailable", SingBoxCoreManager.getCoreVersion(), "version unavailable");

            String valErr =
                    SingBoxCoreManager.validateSingleConfig(
                            "vless://11111111-2222-3333-4444-555555555555@example.com:443?security=tls#n");
            check(valErr != null && valErr.contains("unavailable"),
                    "validateSingleConfig must reject (not pass) when native libbox missing");

            BrowserProfileProxyConfig sbCfg =
                    BrowserProfileProxyConfig.singBox("hy2://pw@127.0.0.1/");
            LocalSocks5AuthBridge.TestResult res = SingBoxCoreManager.testConfig(sbCfg, 500);
            check(!res.ok && res.errorDetail.contains("unavailable"),
                    "testConfig must fail when native libbox missing");

            Map<String, BrowserProfileProxyConfig> map = new LinkedHashMap<>();
            map.put("Profile 1", sbCfg);
            check(!SingBoxCoreManager.syncAllProfiles(map),
                    "syncAllProfiles must return false when native libbox missing");
            check(SingBoxCoreManager.getLastError() != null
                            && SingBoxCoreManager.getLastError().contains("unavailable"),
                    "lastError reports unavailable ABI");
            checkEq(
                    null,
                    SingBoxCoreManager.syncAndResolveProxyServerForProfile("Profile 1", sbCfg, map),
                    "unsupported ABI resolves null proxy target");
        } finally {
            libbox.Libbox.resetForTest();
        }
        check(SingBoxCoreManager.isCoreAvailable(), "isCoreAvailable restored after mock reset");
    }

    private static void testStartFailureRemainsFailClosed() {
        libbox.Libbox.resetForTest();
        try {
            BrowserProfileProxyConfig sbCfg =
                    BrowserProfileProxyConfig.singBox("hy2://pw@127.0.0.1/");
            Map<String, BrowserProfileProxyConfig> map = new LinkedHashMap<>();
            map.put("Profile 1", sbCfg);

            // Simulate port-in-use / runtime core startup failure on a supported ABI.
            libbox.Libbox.sFailStartKeepRunning = true;
            String proxyTarget =
                    SingBoxCoreManager.syncAndResolveProxyServerForProfile("Profile 1", sbCfg, map);
            check(
                    proxyTarget != null && proxyTarget.startsWith("socks5://127.0.0.1:"),
                    "R11 #1 P1: core start failure must stay fail-closed on loopback port, never DIRECT");
            check(!SingBoxCoreManager.isCoreRunning(), "core is stopped after start failure");
            check(
                    SingBoxCoreManager.getLastError() != null
                            && !SingBoxCoreManager.getLastError().isEmpty(),
                    "lastError surfaces start failure reason for UI");
        } finally {
            libbox.Libbox.resetForTest();
            SingBoxCoreManager.syncAllProfiles(new LinkedHashMap<>());
        }
    }

    private static void testEquivalentCoreRefreshesSlotIdentity() {
        libbox.Libbox.resetForTest();
        BrowserProfileProxyConfig old = BrowserProfileProxyConfig.singBox("socks://127.0.0.1:9900#old");
        BrowserProfileProxyConfig updated = BrowserProfileProxyConfig.singBox("socks://127.0.0.1:9900#new");
        try {
            check(SingBoxCoreManager.syncAllProfiles(Map.of("Work", old)), "start original slot");
            int port = SingBoxCoreManager.runningPort("Work", old);
            check(port > 0, "original slot must be running");
            libbox.Libbox.sFailStartKeepRunning = true;
            check(SingBoxCoreManager.syncAllProfiles(Map.of("Work", updated)),
                    "fragment-only edit should reuse the running core");
            checkEq(port, SingBoxCoreManager.runningPort("Work", updated), "refresh slot metadata");
            checkEq(-1, SingBoxCoreManager.runningPort("Work", old), "invalidate stale metadata");
        } finally {
            SingBoxCoreManager.syncAllProfiles(new LinkedHashMap<>());
            libbox.Libbox.resetForTest();
        }
    }

    public static void main(String[] args) {
        testUriSchemesAndJson();
        testPortAllocationAndMultiProfileCoreConfig();
        testCoreManagerFaultIsolation();
        testUnsupportedAbiFailsClosed();
        testStartFailureRemainsFailClosed();
        testEquivalentCoreRefreshesSlotIdentity();
        System.out.println("ALL_SINGBOX_JVM_TESTS_PASSED (" + sPassed + " assertions)");
    }
}
