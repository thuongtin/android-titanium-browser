package org.chromium.chrome.browser.profiles;

import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.FutureTask;

/** Real loopback peers, stub preferences and libbox. Only run inside the isolated test namespace. */
public final class ProfileProbeTest {
    private static final String DIR = "Work";

    private static void reject(int mode) throws Exception {
        try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            server.setSoTimeout(5000);
            int port = server.getLocalPort();
            System.out.println("proxy " + port);
            BrowserProfileProxyConfig cfg =
                    new BrowserProfileProxyConfig(mode, "127.0.0.1", port, "", "");
            BrowserProfileProxyStore.saved = cfg;
            FutureTask<Boolean> peer = new FutureTask<>(() -> {
                try (Socket socket = server.accept()) {
                    socket.setSoTimeout(5000);
                    var in = socket.getInputStream();
                    var out = socket.getOutputStream();
                    if (mode == BrowserProfileProxyConfig.TYPE_HTTP) {
                        String request = new String(in.readNBytes(8), StandardCharsets.US_ASCII);
                        assert request.equals("CONNECT ");
                        out.write("HTTP/1.1 407 Denied\r\n\r\n".getBytes(StandardCharsets.US_ASCII));
                    } else {
                        assert in.readNBytes(3)[0] == 5;
                        out.write(new byte[] {5, 0});
                        assert in.readNBytes(4)[3] == 3;
                        String host = new String(in.readNBytes(in.read()), StandardCharsets.US_ASCII);
                        assert host.equals("connectivitycheck.gstatic.com");
                        assert in.read() == 1 && in.read() == 187;
                        out.write(new byte[] {5, 5, 0, 1});
                    }
                }
                return true;
            });
            new Thread(peer).start();
            assert ProfileProbe.check(DIR, cfg) != ProfileProbe.Result.OK;
            assert peer.get();
        }
    }

    public static void main(String[] args) throws Exception {
        reject(BrowserProfileProxyConfig.TYPE_HTTP);
        reject(BrowserProfileProxyConfig.TYPE_SOCKS5);
        var cfg = BrowserProfileProxyConfig.singBox("socks://127.0.0.1:9900");
        BrowserProfileProxyStore.saved = cfg;
        assert SingBoxCoreManager.syncAllProfiles(Map.of(DIR, cfg));
        assert SingBoxCoreManager.runningPort(DIR, cfg) > 0;
        assert SingBoxCoreManager.runningPort("Other", cfg) < 0;
        SingBoxCoreManager.stopForKillSwitch();
        assert ProfileProbe.check(DIR, cfg) == ProfileProbe.Result.NO_ROUTE;
        assert ProfileProbe.check(DIR, BrowserProfileProxyConfig.direct()) == ProfileProbe.Result.CHANGED;
        var named = new BrowserProfileProxyConfig(1, "proxy.invalid", 1080, "", "");
        BrowserProfileProxyStore.saved = named;
        assert ProfileProbe.check(DIR, named) == ProfileProbe.Result.NO_ROUTE;
    }
}
