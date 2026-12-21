// Copyright 2026 The Chromium Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package org.chromium.chrome.browser.profiles;

import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.management.ManagementFactory;
import java.lang.management.OperatingSystemMXBean;
import java.lang.reflect.Method;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicReference;

/** Standalone JVM unit tests for BrowserProfileProxyConfig and LocalSocks5AuthBridge. */
public final class BrowserProfileProxyTest {
    private static int sPassed;

    private static void check(boolean cond, String msg) {
        if (!cond) {
            throw new AssertionError("FAIL: " + msg);
        }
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

    private static void testConfigNormalizationAndValidation() {
        BrowserProfileProxyConfig direct = BrowserProfileProxyConfig.direct();
        check(!direct.isEnabled(), "direct isEnabled must be false");
        check(direct.isValid(), "direct must be valid");
        checkEq("", direct.toChromiumProxyServer(), "direct proxy server empty");
        checkEq("", direct.toBadgeLabel(), "direct badge empty");

        BrowserProfileProxyConfig socks =
                new BrowserProfileProxyConfig(
                        BrowserProfileProxyConfig.TYPE_SOCKS5, " 127.0.0.1 ", 1080, "", "");
        check(socks.isEnabled(), "socks valid");
        check(!socks.hasAuth(), "socks no auth");
        check(!socks.requiresLocalSocks5AuthBridge(), "socks no-auth does not need bridge");
        checkEq("socks5://127.0.0.1:1080", socks.toChromiumProxyServer(), "socks5 uri");
        checkEq("SOCKS5 · 127.0.0.1:1080", socks.toBadgeLabel(), "socks5 badge");

        BrowserProfileProxyConfig ipv6Http =
                new BrowserProfileProxyConfig(
                        BrowserProfileProxyConfig.TYPE_HTTP,
                        "[::1]",
                        8080,
                        " alice ",
                        "s3cr3t\"\\pass");
        check(ipv6Http.isEnabled(), "ipv6 http enabled");
        check(ipv6Http.hasAuth(), "ipv6 http has auth");
        check(!ipv6Http.requiresLocalSocks5AuthBridge(), "http does not use socks5 bridge");
        checkEq("http://[::1]:8080", ipv6Http.toChromiumProxyServer(), "ipv6 uri brackets");
        checkEq("HTTP · [::1]:8080 (auth)", ipv6Http.toBadgeLabel(), "ipv6 badge");
        checkEq("••••••", ipv6Http.maskedPassword(), "masked password");
        check(!ipv6Http.toString().contains("s3cr3t"), "toString must never leak password");
        check(!ipv6Http.toBadgeLabel().contains("s3cr3t"), "badge must never leak password");

        // JSON round-trip preserves quotes, backslashes, and credentials.
        String json = ipv6Http.toJsonString();
        BrowserProfileProxyConfig restored = BrowserProfileProxyConfig.fromJsonString(json);
        checkEq(ipv6Http, restored, "JSON round-trip equals");
        checkEq("s3cr3t\"\\pass", restored.password, "JSON escaped password round-trip");

        // Corrupt / empty JSON safely falls back to direct.
        checkEq(
                BrowserProfileProxyConfig.direct(),
                BrowserProfileProxyConfig.fromJsonString(null),
                "null JSON -> direct");
        checkEq(
                BrowserProfileProxyConfig.direct(),
                BrowserProfileProxyConfig.fromJsonString("{bad json"),
                "corrupt JSON -> direct");

        // Injection & invalid host/port rejections (including Chromium ProxyRules '=' delimiter).
        check(!BrowserProfileProxyConfig.isValidHost(""), "empty host invalid");
        check(!BrowserProfileProxyConfig.isValidHost("."), "single dot invalid");
        check(!BrowserProfileProxyConfig.isValidHost("proxy=example.com"), "equals invalid");
        check(!BrowserProfileProxyConfig.isValidHost("http=127.0.0.1"), "scheme equals invalid");
        check(!BrowserProfileProxyConfig.isValidHost("[proxy=a]"), "bracketed equals invalid");
        check(!BrowserProfileProxyConfig.isValidHost("127.0.0.1;DIRECT"), "semicolon invalid");
        check(!BrowserProfileProxyConfig.isValidHost("127.0.0.1,DIRECT"), "comma invalid");
        check(!BrowserProfileProxyConfig.isValidHost("proxy host"), "space invalid");
        check(!BrowserProfileProxyConfig.isValidHost("proxy\thost"), "tab invalid");
        check(!BrowserProfileProxyConfig.isValidHost("user@host"), "at-sign invalid");
        check(!BrowserProfileProxyConfig.isValidHost("http://host"), "slash invalid");
        check(!BrowserProfileProxyConfig.isValidHost("example.com:8080"), "host:port invalid");
        check(!BrowserProfileProxyConfig.isValidHost("127.0.0.1:8080"), "ipv4:port invalid");
        check(!BrowserProfileProxyConfig.isValidHost("proxy[1].com"), "embedded brackets invalid");
        BrowserProfileProxyConfig eqProxy =
                new BrowserProfileProxyConfig(
                        BrowserProfileProxyConfig.TYPE_HTTP, "proxy=example.com", 8080, "", "");
        checkEq(
                BrowserProfileProxyConfig.ERROR_INVALID_HOST,
                eqProxy.validate(),
                "host with '=' must fail validate()");
        check(!eqProxy.isEnabled(), "host with '=' must not be enabled");
        check(BrowserProfileProxyConfig.isValidHost("127.0.0.1"), "ipv4 valid");
        check(BrowserProfileProxyConfig.isValidHost("proxy-01.example.com"), "domain valid");
        check(BrowserProfileProxyConfig.isValidHost("my_proxy.internal"), "underscore host valid");
        check(BrowserProfileProxyConfig.isValidHost("::1"), "ipv6 loopback valid");
        check(BrowserProfileProxyConfig.isValidHost("[::1]"), "bracketed ipv6 valid");
        check(BrowserProfileProxyConfig.isValidHost("2001:db8::1"), "ipv6 full valid");
        check(BrowserProfileProxyConfig.isValidHost("::ffff:127.0.0.1"), "ipv4-mapped ipv6 valid");
        checkEq(-1, BrowserProfileProxyConfig.parsePort("0"), "port 0 invalid");
        checkEq(-1, BrowserProfileProxyConfig.parsePort("65536"), "port 65536 invalid");
        checkEq(-1, BrowserProfileProxyConfig.parsePort("abc"), "non-numeric port invalid");
        checkEq(1, BrowserProfileProxyConfig.parsePort("1"), "port 1 valid");
        checkEq(65535, BrowserProfileProxyConfig.parsePort("65535"), "port 65535 valid");
    }

    private static byte[] readExact(InputStream in, int len) throws IOException {
        byte[] buf = new byte[len];
        int off = 0;
        while (off < len) {
            int n = in.read(buf, off, len - off);
            if (n < 0) throw new EOFException();
            off += n;
        }
        return buf;
    }

    private static void testSocks5AuthBridgeEndToEnd() throws Exception {
        InetAddress loopback = InetAddress.getByAddress(new byte[] {127, 0, 0, 1});
        AtomicReference<String> observedRemoteHost = new AtomicReference<>("");
        AtomicReference<String> observedAuthUser = new AtomicReference<>("");

        // Start a minimal mock upstream SOCKS5 server requiring RFC 1929 user="u1", pass="p1".
        try (ServerSocket mockUpstream = new ServerSocket(0, 16, loopback)) {
            int upstreamPort = mockUpstream.getLocalPort();
            Thread serverThread =
                    new Thread(
                            () -> {
                                while (!mockUpstream.isClosed()) {
                                    try {
                                        Socket s = mockUpstream.accept();
                                        handleMockUpstream(
                                                s, observedAuthUser, observedRemoteHost);
                                    } catch (IOException ignored) {
                                        break;
                                    }
                                }
                            });
            serverThread.setDaemon(true);
            serverThread.start();

            // 1. Test connection with valid credentials succeeds.
            BrowserProfileProxyConfig validCfg =
                    new BrowserProfileProxyConfig(
                            BrowserProfileProxyConfig.TYPE_SOCKS5,
                            "127.0.0.1",
                            upstreamPort,
                            "u1",
                            "p1");
            check(validCfg.requiresLocalSocks5AuthBridge(), "socks5 with auth requires bridge");
            LocalSocks5AuthBridge.TestResult okRes =
                    LocalSocks5AuthBridge.testConnection(validCfg, 3000);
            check(okRes.ok, "valid SOCKS5 auth testConnection must succeed: " + okRes.errorDetail);

            // 2. Test connection with wrong password fails.
            BrowserProfileProxyConfig badCfg =
                    new BrowserProfileProxyConfig(
                            BrowserProfileProxyConfig.TYPE_SOCKS5,
                            "127.0.0.1",
                            upstreamPort,
                            "u1",
                            "wrong");
            LocalSocks5AuthBridge.TestResult badRes =
                    LocalSocks5AuthBridge.testConnection(badCfg, 3000);
            check(!badRes.ok, "wrong password must fail testConnection");

            // 3. Full bridge relay: client speaks 0x00 no-auth to bridge, bridge authenticates
            //    with RFC 1929 0x02 to mockUpstream and preserves ATYP=0x03 domain!
            int localPort = LocalSocks5AuthBridge.startOrUpdate("Profile 1", validCfg);
            check(localPort > 0, "bridge bound local port");
            int reusedPort = LocalSocks5AuthBridge.startOrUpdate("Profile 1", validCfg);
            checkEq(localPort, reusedPort, "identical config reuses existing bridge port");

            try (Socket client = new Socket(loopback, localPort)) {
                client.setSoTimeout(3000);
                OutputStream out = client.getOutputStream();
                InputStream in = client.getInputStream();

                // Chromium-style no-auth greeting.
                out.write(new byte[] {0x05, 0x01, 0x00});
                out.flush();
                byte[] greet = readExact(in, 2);
                checkEq(5, greet[0] & 0xFF, "bridge socks version");
                checkEq(0, greet[1] & 0xFF, "bridge selects no-auth");

                // Chromium-style ATYP=0x03 remote domain CONNECT request.
                byte[] domain = "example.com".getBytes(StandardCharsets.UTF_8);
                ByteArrayOutputStream req = new ByteArrayOutputStream();
                req.write(new byte[] {0x05, 0x01, 0x00, 0x03, (byte) domain.length});
                req.write(domain);
                req.write(new byte[] {0x01, (byte) 0xBB}); // port 443
                out.write(req.toByteArray());
                out.flush();

                byte[] reply = readExact(in, 10);
                checkEq(0, reply[1] & 0xFF, "upstream connect succeeded");

                out.write("PING".getBytes(StandardCharsets.UTF_8));
                out.flush();
                byte[] echoed = readExact(in, 4);
                checkEq("PONG", new String(echoed, StandardCharsets.UTF_8), "full duplex relay");
                checkEq("u1", observedAuthUser.get(), "upstream verified RFC 1929 user");
                checkEq(
                        "example.com:443",
                        observedRemoteHost.get(),
                        "remote DNS domain preserved via ATYP=0x03");
            }

            // 4. Regression test (Codex finding #6): 50 consecutive authenticated relays must not
            //    leak socket file descriptors after both directions finish.
            long fdBefore = readOpenFdCount();
            for (int i = 0; i < 50; i++) {
                try (Socket c = new Socket(loopback, localPort)) {
                    c.setSoTimeout(3000);
                    OutputStream out = c.getOutputStream();
                    InputStream in = c.getInputStream();
                    out.write(new byte[] {0x05, 0x01, 0x00});
                    out.flush();
                    readExact(in, 2);
                    byte[] dom = "fdcheck.example".getBytes(StandardCharsets.UTF_8);
                    ByteArrayOutputStream r = new ByteArrayOutputStream();
                    r.write(new byte[] {0x05, 0x01, 0x00, 0x03, (byte) dom.length});
                    r.write(dom);
                    r.write(new byte[] {0x01, (byte) 0xBB});
                    out.write(r.toByteArray());
                    out.flush();
                    readExact(in, 10);
                    out.write("PING".getBytes(StandardCharsets.UTF_8));
                    out.flush();
                    checkEq("PONG", new String(readExact(in, 4), StandardCharsets.UTF_8), "fd loop");
                }
            }
            // Brief settle for async relay thread completion.
            Thread.sleep(250);
            long fdAfter = readOpenFdCount();
            if (fdBefore >= 0 && fdAfter >= 0) {
                long delta = fdAfter - fdBefore;
                check(
                        delta <= 6,
                        "SOCKS5 relay leaked FDs across 50 connections: before="
                                + fdBefore
                                + " after="
                                + fdAfter
                                + " delta="
                                + delta);
            }
            // 5. Regression test (Codex R4 #1): stop(profile) MUST close already-established
            //    relay socket pairs immediately (active CONNECTed client cannot keep relaying
            //    PING/PONG through old proxy after reconfigure/delete, and FDs are released).
            long fdBeforeActive = readOpenFdCount();
            int stopPort = LocalSocks5AuthBridge.startOrUpdate("Profile StopTest", validCfg);
            check(stopPort > 0, "stop-test bridge bound local port");
            try (Socket liveClient = new Socket(loopback, stopPort)) {
                liveClient.setSoTimeout(3000);
                OutputStream out = liveClient.getOutputStream();
                InputStream in = liveClient.getInputStream();

                // Establish SOCKS5 tunnel up to relay phase (before sending PING).
                out.write(new byte[] {0x05, 0x01, 0x00});
                out.flush();
                readExact(in, 2);
                byte[] dom = "active-stop.example".getBytes(StandardCharsets.UTF_8);
                ByteArrayOutputStream r = new ByteArrayOutputStream();
                r.write(new byte[] {0x05, 0x01, 0x00, 0x03, (byte) dom.length});
                r.write(dom);
                r.write(new byte[] {0x01, (byte) 0xBB});
                out.write(r.toByteArray());
                out.flush();
                byte[] rep = readExact(in, 10);
                checkEq(0, rep[1] & 0xFF, "active relay established before stop");

                // Stop bridge while relay is active; existing client/upstream sockets must close.
                LocalSocks5AuthBridge.stop("Profile StopTest");
                boolean closedOnRelay = false;
                try {
                    out.write("PING".getBytes(StandardCharsets.UTF_8));
                    out.flush();
                    byte[] resp = readExact(in, 4);
                    check(
                            !"PONG".equals(new String(resp, StandardCharsets.UTF_8)),
                            "stopped bridge must not continue relaying PING/PONG");
                } catch (IOException expected) {
                    closedOnRelay = true;
                }
                check(closedOnRelay, "active relay socket must receive EOF/IOException after stop()");
            }
            Thread.sleep(200);
            long fdAfterActive = readOpenFdCount();
            if (fdBeforeActive >= 0 && fdAfterActive >= 0) {
                long delta = fdAfterActive - fdBeforeActive;
                check(
                        delta <= 4,
                        "stop() leaked active relay FDs: before="
                                + fdBeforeActive
                                + " after="
                                + fdAfterActive);
            }
            LocalSocks5AuthBridge.stopAll();
        }
    }

    private static long readOpenFdCount() {
        try {
            OperatingSystemMXBean os = ManagementFactory.getOperatingSystemMXBean();
            Method m = os.getClass().getMethod("getOpenFileDescriptorCount");
            m.setAccessible(true);
            Object v = m.invoke(os);
            if (v instanceof Long) return (Long) v;
        } catch (Throwable ignored) {
            // Non-Unix JVM fallback.
        }
        return -1L;
    }

    private static void handleMockUpstream(
            Socket s,
            AtomicReference<String> observedAuthUser,
            AtomicReference<String> observedRemoteHost) {
        try (Socket sock = s) {
            sock.setSoTimeout(3000);
            InputStream in = sock.getInputStream();
            OutputStream out = sock.getOutputStream();

            byte[] greet = readExact(in, 2);
            int nMethods = greet[1] & 0xFF;
            byte[] methods = readExact(in, nMethods);
            boolean offersUserPass = false;
            for (byte m : methods) {
                if ((m & 0xFF) == 0x02) offersUserPass = true;
            }
            if (!offersUserPass) {
                out.write(new byte[] {0x05, (byte) 0xFF});
                out.flush();
                return;
            }
            out.write(new byte[] {0x05, 0x02});
            out.flush();

            // RFC 1929 subnegotiation.
            readExact(in, 1); // version 0x01
            int uLen = readExact(in, 1)[0] & 0xFF;
            String user = new String(readExact(in, uLen), StandardCharsets.UTF_8);
            int pLen = readExact(in, 1)[0] & 0xFF;
            String pass = new String(readExact(in, pLen), StandardCharsets.UTF_8);
            if (!"u1".equals(user) || !"p1".equals(pass)) {
                out.write(new byte[] {0x01, 0x01});
                out.flush();
                return;
            }
            observedAuthUser.set(user);
            out.write(new byte[] {0x01, 0x00});
            out.flush();

            // Optional CONNECT (testConnection closes right after auth succeeds).
            int first = in.read();
            if (first < 0) return;
            byte[] restHead = readExact(in, 3);
            int atyp = restHead[2] & 0xFF;
            if (atyp == 0x03) {
                int dLen = readExact(in, 1)[0] & 0xFF;
                String host = new String(readExact(in, dLen), StandardCharsets.UTF_8);
                byte[] pBytes = readExact(in, 2);
                int port = ((pBytes[0] & 0xFF) << 8) | (pBytes[1] & 0xFF);
                observedRemoteHost.set(host + ":" + port);
            }
            out.write(new byte[] {0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 0});
            out.flush();

            byte[] ping = readExact(in, 4);
            if ("PING".equals(new String(ping, StandardCharsets.UTF_8))) {
                out.write("PONG".getBytes(StandardCharsets.UTF_8));
                out.flush();
            }
        } catch (IOException ignored) {
            // Expected on testConnection close or auth failure.
        }
    }

    public static void main(String[] args) throws Exception {
        testConfigNormalizationAndValidation();
        testSocks5AuthBridgeEndToEnd();
        System.out.println("ALL_PROXY_JVM_TESTS_PASSED (" + sPassed + " assertions)");
    }
}
