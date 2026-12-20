// Package libbox provides a minimal, VpnService-free gomobile facade around
// upstream github.com/sagernet/sing-box for per-profile loopback SOCKS5
// inbound routing inside Titanium Browser.
package libbox

import (
	"context"
	"errors"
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
	mu       sync.Mutex
	instance *box.Box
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

// CheckConfig validates a sing-box JSON configuration without starting sockets.
func CheckConfig(configJSON string) error {
	ctx := buildContext()
	_, err := parseOptions(ctx, configJSON)
	return err
}

// Start replaces any active sing-box instance with a fresh one using configJSON.
func Start(configJSON string) error {
	ctx := buildContext()
	opts, err := parseOptions(ctx, configJSON)
	if err != nil {
		return err
	}

	mu.Lock()
	defer mu.Unlock()

	if instance != nil {
		_ = instance.Close()
		instance = nil
	}

	next, err := box.New(box.Options{
		Context: ctx,
		Options: opts,
	})
	if err != nil {
		return err
	}
	if err := next.Start(); err != nil {
		_ = next.Close()
		return err
	}
	instance = next
	return nil
}

// Stop closes the active sing-box instance if running.
func Stop() error {
	mu.Lock()
	defer mu.Unlock()

	if instance == nil {
		return nil
	}
	err := instance.Close()
	instance = nil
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
