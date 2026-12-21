// Package libbox provides a minimal, VpnService-free gomobile facade around
// upstream github.com/sagernet/sing-box for per-profile loopback SOCKS5
// inbound routing inside Titanium Browser.
package libbox

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync"

	box "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/adapter/endpoint"
	"github.com/sagernet/sing-box/adapter/inbound"
	"github.com/sagernet/sing-box/adapter/outbound"
	"github.com/sagernet/sing-box/adapter/service"
	C "github.com/sagernet/sing-box/constant"
	"github.com/sagernet/sing-box/dns"
	"github.com/sagernet/sing-box/dns/transport"
	"github.com/sagernet/sing-box/dns/transport/hosts"
	"github.com/sagernet/sing-box/dns/transport/local"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing-box/protocol/anytls"
	"github.com/sagernet/sing-box/protocol/block"
	"github.com/sagernet/sing-box/protocol/direct"
	"github.com/sagernet/sing-box/protocol/group"
	"github.com/sagernet/sing-box/protocol/http"
	"github.com/sagernet/sing-box/protocol/hysteria2"
	"github.com/sagernet/sing-box/protocol/mixed"
	"github.com/sagernet/sing-box/protocol/shadowsocks"
	"github.com/sagernet/sing-box/protocol/socks"
	"github.com/sagernet/sing-box/protocol/trojan"
	"github.com/sagernet/sing-box/protocol/tuic"
	"github.com/sagernet/sing-box/protocol/vless"
	"github.com/sagernet/sing-box/protocol/vmess"
	"github.com/sagernet/sing/common/json"
)

var (
	mu               sync.Mutex
	instance         *box.Box
	activeConfigJSON string
)

func buildContext() context.Context {
	inReg := inbound.NewRegistry()
	socks.RegisterInbound(inReg)
	http.RegisterInbound(inReg)
	mixed.RegisterInbound(inReg)

	outReg := outbound.NewRegistry()
	direct.RegisterOutbound(outReg)
	block.RegisterOutbound(outReg)
	socks.RegisterOutbound(outReg)
	http.RegisterOutbound(outReg)
	shadowsocks.RegisterOutbound(outReg)
	vmess.RegisterOutbound(outReg)
	trojan.RegisterOutbound(outReg)
	vless.RegisterOutbound(outReg)
	hysteria2.RegisterOutbound(outReg)
	tuic.RegisterOutbound(outReg)
	anytls.RegisterOutbound(outReg)
	group.RegisterSelector(outReg)
	group.RegisterURLTest(outReg)

	dnsReg := dns.NewTransportRegistry()
	transport.RegisterUDP(dnsReg)
	transport.RegisterTCP(dnsReg)
	transport.RegisterTLS(dnsReg)
	transport.RegisterHTTPS(dnsReg)
	hosts.RegisterTransport(dnsReg)
	local.RegisterTransport(dnsReg)

	epReg := endpoint.NewRegistry()
	svcReg := service.NewRegistry()
	return box.Context(context.Background(), inReg, outReg, epReg, dnsReg, svcReg)
}

func parseOptions(ctx context.Context, configJSON string) (option.Options, error) {
	if configJSON == "" {
		return option.Options{}, errors.New("empty sing-box config")
	}
	return json.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
}

func isValidUUID(s string) bool {
	if len(s) != 36 {
		return false
	}
	for i := 0; i < 36; i++ {
		c := s[i]
		if i == 8 || i == 13 || i == 18 || i == 23 {
			if c != '-' {
				return false
			}
			continue
		}
		if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')) {
			return false
		}
	}
	return true
}

func validateSemanticOptions(opts option.Options) error {
	for _, ob := range opts.Outbounds {
		switch o := ob.Options.(type) {
		case *option.VLESSOutboundOptions:
			if !isValidUUID(strings.TrimSpace(o.UUID)) {
				return fmt.Errorf("outbound %q: invalid vless uuid", ob.Tag)
			}
			if strings.TrimSpace(o.Server) == "" || o.ServerPort == 0 {
				return fmt.Errorf("outbound %q: missing server or server_port", ob.Tag)
			}
		case *option.VMessOutboundOptions:
			if !isValidUUID(strings.TrimSpace(o.UUID)) {
				return fmt.Errorf("outbound %q: invalid vmess uuid", ob.Tag)
			}
			if strings.TrimSpace(o.Server) == "" || o.ServerPort == 0 {
				return fmt.Errorf("outbound %q: missing server or server_port", ob.Tag)
			}
		case *option.TUICOutboundOptions:
			if !isValidUUID(strings.TrimSpace(o.UUID)) {
				return fmt.Errorf("outbound %q: invalid tuic uuid", ob.Tag)
			}
			if strings.TrimSpace(o.Server) == "" || o.ServerPort == 0 {
				return fmt.Errorf("outbound %q: missing server or server_port", ob.Tag)
			}
		case *option.ShadowsocksOutboundOptions:
			if strings.TrimSpace(o.Server) == "" || o.ServerPort == 0 || strings.TrimSpace(o.Method) == "" {
				return fmt.Errorf("outbound %q: invalid shadowsocks server/method", ob.Tag)
			}
		case *option.TrojanOutboundOptions:
			if strings.TrimSpace(o.Server) == "" || o.ServerPort == 0 || o.Password == "" {
				return fmt.Errorf("outbound %q: invalid trojan server/password", ob.Tag)
			}
		case *option.Hysteria2OutboundOptions:
			if strings.TrimSpace(o.Server) == "" || o.ServerPort == 0 || o.Password == "" {
				return fmt.Errorf("outbound %q: invalid hysteria2 server/password", ob.Tag)
			}
		}
	}
	return nil
}

func constructBox(configJSON string) (*box.Box, error) {
	ctx := buildContext()
	opts, err := parseOptions(ctx, configJSON)
	if err != nil {
		return nil, err
	}
	if err := validateSemanticOptions(opts); err != nil {
		return nil, err
	}
	return box.New(box.Options{
		Context: ctx,
		Options: opts,
	})
}

// CheckConfig validates both JSON syntax and full sing-box outbound/DNS/route
// semantics by constructing (without starting) a box.Box instance.
func CheckConfig(configJSON string) error {
	b, err := constructBox(configJSON)
	if err != nil {
		return err
	}
	_ = b.Close()
	return nil
}

// Start replaces any active sing-box instance with a fresh one using configJSON.
// The replacement is constructed and semantically validated BEFORE closing the
// existing healthy instance; if starting the replacement fails, the previous
// healthy config is rolled back on a best-effort basis.
func Start(configJSON string) error {
	next, err := constructBox(configJSON)
	if err != nil {
		return err
	}

	mu.Lock()
	defer mu.Unlock()

	prevConfig := activeConfigJSON
	if instance != nil {
		_ = instance.Close()
		instance = nil
		activeConfigJSON = ""
	}

	if err := next.Start(); err != nil {
		_ = next.Close()
		if prevConfig != "" {
			if prevBox, prevErr := constructBox(prevConfig); prevErr == nil {
				if startErr := prevBox.Start(); startErr == nil {
					instance = prevBox
					activeConfigJSON = prevConfig
				} else {
					_ = prevBox.Close()
				}
			}
		}
		return err
	}
	instance = next
	activeConfigJSON = configJSON
	return nil
}

// Stop closes the active sing-box instance if running.
func Stop() error {
	mu.Lock()
	defer mu.Unlock()

	if instance == nil {
		activeConfigJSON = ""
		return nil
	}
	err := instance.Close()
	instance = nil
	activeConfigJSON = ""
	return err
}

// IsRunning reports whether the single embedded sing-box core is running.
func IsRunning() bool {
	mu.Lock()
	defer mu.Unlock()
	return instance != nil
}

// Version returns the embedded upstream sing-box version string.
func Version() string {
	return C.Version
}
