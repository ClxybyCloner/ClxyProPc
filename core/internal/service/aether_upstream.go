package service

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"strings"
	"time"

	"github.com/ClxybyCloner/ClxyProPc/core/internal/aether"
	"github.com/ClxybyCloner/ClxyProPc/core/internal/logx"
	"github.com/ClxybyCloner/ClxyProPc/core/internal/tun"
)

// Scan budgets for the Quantum engine's stages, in the order Android's
// AetherCore runs them: fast reconnect to the last working relay, then a
// full HTTP/2 scan, then HTTP/3. The whole scan (12 + 75 + 75 = 162s)
// fits the app's 180s wait and the daemon's 4-minute Quantum connect
// window.
var (
	aetherQuickTimeout = 12 * time.Second
	aetherH2Timeout    = 75 * time.Second
	aetherH3Timeout    = 75 * time.Second
	// aetherOpenTimeout bounds one tunnel open waiting for the sidecar
	// to serve. The app waits for serving before probing, so this is a
	// backstop for other traffic, not the connect path.
	aetherOpenTimeout = 120 * time.Second
)

// aetherUpstream opens tunnels through the Quantum sidecar's SOCKS5 proxy
// instead of Mozilla sessions. It implements proxy's tunnelOpener
// (OpenTunnel only). UDP is not carried: the opener does not implement
// udpTunnelOpener, so UDP fails fast with ErrUDPPort and clients fall
// back to TCP (browsers fall back from QUIC; DNS goes over the DoH
// exchange, which uses OpenTunnel).
type aetherUpstream struct {
	engine *proxyEngine
}

func (u *aetherUpstream) OpenTunnel(authority string) (net.Conn, error) {
	if err := u.engine.aetherWait(aetherOpenTimeout); err != nil {
		return nil, err
	}
	// While the Psiphon exit runs, tunnels go through its SOCKS, not
	// aether's: the exit is the egress, MASQUE is only the transport.
	// The DNS-over-HTTPS exchange dials through this same opener, so DNS
	// follows the exit by TCP on its own — no mapped DNS is needed.
	if p := u.engine.psiphon; p != nil && p.IsRunning() {
		return dialThroughSocks(p.Addr(), authority)
	}
	addr := u.engine.aether.Addr()
	if addr == "" {
		return nil, errors.New("quantum engine has no SOCKS address")
	}
	// The address is read now, not cached at engine start: a restage
	// rebinds the sidecar on a new port.
	return dialThroughSocks(addr, authority)
}

// dialThroughSocks opens authority through the SOCKS5 proxy at addr
// (no login: the sidecar listens on loopback only).
func dialThroughSocks(addr, authority string) (net.Conn, error) {
	dial, err := tun.SOCKS5Dialer(addr, "", "")
	if err != nil {
		return nil, err
	}
	return dial(context.Background(), authority)
}

// aetherWait waits until the sidecar serves, the scan fails for good, or
// the timeout ends.
func (e *proxyEngine) aetherWait(timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for {
		if e.aether == nil {
			return errors.New("no quantum engine")
		}
		if e.aether.IsServing() {
			return nil
		}
		e.aetherMu.Lock()
		err := e.aetherErr
		e.aetherMu.Unlock()
		if err != nil {
			return err
		}
		if time.Now().After(deadline) {
			return errors.New("quantum engine did not start in time")
		}
		time.Sleep(200 * time.Millisecond)
	}
}

// aetherStatus reports the Quantum engine for the status view.
func (e *proxyEngine) aetherStatus() *AetherStatus {
	if e.aether == nil {
		return nil
	}
	e.aetherMu.Lock()
	err := e.aetherErr
	e.aetherMu.Unlock()
	if err != nil {
		return &AetherStatus{State: "error", Message: err.Error()}
	}
	state, message := e.aether.State()
	return &AetherStatus{State: state, Message: message}
}

func (e *proxyEngine) setAetherErr(err error) {
	e.aetherMu.Lock()
	defer e.aetherMu.Unlock()
	if e.aetherErr == nil {
		e.aetherErr = err
	}
}

// superviseAether runs the sidecar's scan stages for the engine's life:
// fast reconnect to the cached peer, then HTTP/2, then HTTP/3. A stage
// that times out restages with the next scan; a stage whose process exits
// (registration failure, bind error, crash) ends the scan — the same
// binary would fail the same way again. The quick stage dials the cached
// relay with its own SNI (v1.5.47); the scan stages use the default SNI.
func (e *proxyEngine) superviseAether(ctx context.Context, cachedPeer, cachedSNI string) {
	proc := e.aether
	type stage struct {
		useH3  bool
		peer   string
		sni    string
		budget time.Duration
	}
	if cachedSNI == "" {
		cachedSNI = aether.DefaultMasqueSNI
	}
	stages := []stage{{budget: aetherH2Timeout, sni: aether.DefaultMasqueSNI}}
	if cachedPeer != "" {
		stages = []stage{
			{peer: cachedPeer, sni: cachedSNI, budget: aetherQuickTimeout},
			{budget: aetherH2Timeout, sni: aether.DefaultMasqueSNI},
			{useH3: true, budget: aetherH3Timeout, sni: aether.DefaultMasqueSNI},
		}
	} else {
		stages = append(stages, stage{useH3: true, budget: aetherH3Timeout, sni: aether.DefaultMasqueSNI})
	}

	for i, st := range stages {
		select {
		case <-ctx.Done():
			return
		default:
		}
		if err := proc.Start(ctx, st.useH3, st.peer, st.sni); err != nil {
			e.setAetherErr(err)
			return
		}
		err := proc.WaitServing(st.budget)
		if err == nil || proc.IsServing() {
			logx.Info("quantum engine serving stage=%s", proc.Stage())
			// After a MASQUE stage succeeds: bring the Psiphon exit up
			// when it is enabled, before the engine reports ready (the
			// Android finishConnect step). A failed exit fails this
			// connect (retryConnect checks psiphonError) rather than
			// silently handing the user plain Quantum's Tehran IP.
			// The failure stays on the exit, not on aether: aether is
			// serving.
			_ = e.startPsiphon(ctx)
			return
		}
		if proc.Terminal() {
			// The process exited: registration refused, bind failed,
			// or a crash. Restaging will not help.
			e.setAetherErr(err)
			return
		}
		if ctx.Err() != nil {
			// The engine is stopping (user cancelled, proxy off): the
			// scan was cut short, it did not time out. Reporting a
			// timeout here logged "stage timed out … budget=1m15s"
			// for a stage that only ran 24s, and sent the user
			// chasing a 75s budget the stage never got (2026-12-01).
			return
		}
		// The scan found nothing in budget. Restage unless this was the
		// last stage.
		proc.MarkTimeout(st.budget)
		logx.Info("quantum stage timed out stage=%s budget=%s", proc.Stage(), st.budget)
		_ = proc.Stop()
		if i == len(stages)-1 {
			e.setAetherErr(fmt.Errorf("quantum found no working relay"))
			return
		}
	}
}

// readCachedPeer reads the working relay the last run found: the
// endpoint and the SNI it dialed with ("", default SNI) when there is
// none. The file holds `endpoint` on line 1 and the SNI on line 2
// (v1.5.47); a one-line file from an older version still reads, with
// the SNI defaulting.
func readCachedPeer(path string) (string, string) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return "", aether.DefaultMasqueSNI
	}
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	peer := strings.TrimSpace(lines[0])
	if _, _, err := net.SplitHostPort(peer); err != nil {
		return "", aether.DefaultMasqueSNI
	}
	sni := aether.DefaultMasqueSNI
	if len(lines) > 1 {
		if s := strings.TrimSpace(lines[1]); s != "" {
			sni = s
		}
	}
	return peer, sni
}

// aetherPeerFile is where the working relay is cached, next to the
// identity.
func aetherPeerFile(dataDir string) string {
	return dataDir + string(os.PathSeparator) + "aether-peer.txt"
}
