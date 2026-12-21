package libbox

import "testing"

func TestCheckConfigRejectsSemanticErrors(t *testing.T) {
	badVless := `{"log":{"disabled":true},"dns":{"servers":[{"tag":"dns-local","type":"local"}],"final":"dns-local"},"inbounds":[{"type":"socks","tag":"in-A","listen":"127.0.0.1","listen_port":19801}],"outbounds":[{"type":"vless","tag":"out-A","server":"example.com","server_port":443,"uuid":"not-a-uuid"},{"type":"block","tag":"block"}],"route":{"rules":[{"inbound":["in-A"],"outbound":"out-A"}],"final":"block"}}`
	if err := CheckConfig(badVless); err == nil {
		t.Fatalf("expected CheckConfig to reject invalid VLESS UUID")
	}

	badSsMethod := `{"log":{"disabled":true},"dns":{"servers":[{"tag":"dns-local","type":"local"}],"final":"dns-local"},"inbounds":[{"type":"socks","tag":"in-A","listen":"127.0.0.1","listen_port":19801}],"outbounds":[{"type":"shadowsocks","tag":"out-A","server":"example.com","server_port":8388,"method":"bogus-cipher","password":"pw"},{"type":"block","tag":"block"}],"route":{"rules":[{"inbound":["in-A"],"outbound":"out-A"}],"final":"block"}}`
	if err := CheckConfig(badSsMethod); err == nil {
		t.Fatalf("expected CheckConfig to reject invalid Shadowsocks cipher via box.New")
	}

	validSocks := `{"log":{"disabled":true},"dns":{"servers":[{"tag":"dns-local","type":"local"}],"final":"dns-local"},"inbounds":[{"type":"socks","tag":"in-A","listen":"127.0.0.1","listen_port":19802}],"outbounds":[{"type":"socks","tag":"out-A","server":"127.0.0.1","server_port":18081},{"type":"block","tag":"block"}],"route":{"rules":[{"inbound":["in-A"],"outbound":"out-A"}],"final":"block"}}`
	if err := CheckConfig(validSocks); err != nil {
		t.Fatalf("expected valid SOCKS5 config to pass CheckConfig, got: %v", err)
	}
}

func TestStartPreservesHealthyInstanceOnInvalidReplacement(t *testing.T) {
	validSocks := `{"log":{"disabled":true},"dns":{"servers":[{"tag":"dns-local","type":"local"}],"final":"dns-local"},"inbounds":[{"type":"socks","tag":"in-A","listen":"127.0.0.1","listen_port":19803}],"outbounds":[{"type":"socks","tag":"out-A","server":"127.0.0.1","server_port":18081},{"type":"block","tag":"block"}],"route":{"rules":[{"inbound":["in-A"],"outbound":"out-A"}],"final":"block"}}`
	badVless := `{"log":{"disabled":true},"dns":{"servers":[{"tag":"dns-local","type":"local"}],"final":"dns-local"},"inbounds":[{"type":"socks","tag":"in-A","listen":"127.0.0.1","listen_port":19803}],"outbounds":[{"type":"vless","tag":"out-A","server":"example.com","server_port":443,"uuid":"not-a-uuid"},{"type":"block","tag":"block"}],"route":{"rules":[{"inbound":["in-A"],"outbound":"out-A"}],"final":"block"}}`

	if err := Start(validSocks); err != nil {
		t.Fatalf("initial Start failed: %v", err)
	}
	defer func() { _ = Stop() }()

	if !IsRunning() {
		t.Fatalf("expected core to be running after valid Start")
	}
	if err := Start(badVless); err == nil {
		t.Fatalf("expected invalid replacement Start to fail")
	}
	if !IsRunning() {
		t.Fatalf("healthy core must remain running when replacement Start fails semantic validation")
	}
}
