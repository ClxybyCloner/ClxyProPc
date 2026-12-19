package proxy

import (
	"errors"
	"fmt"
	"net/http"
	"testing"
	"time"
)

func fakeClock(start time.Time) (func() time.Time, func(time.Duration)) {
	now := start
	return func() time.Time { return now }, func(d time.Duration) { now = now.Add(d) }
}

func TestOpenFailureLimiterFirstLogsRepeatsCounted(t *testing.T) {
	clock, advance := fakeClock(time.Date(2026, 12, 19, 18, 33, 0, 0, time.UTC))
	limiter := &openFailureLimiter{now: clock}
	key := "gateway|example.com:443"

	if log, repeated := limiter.allow(key); !log || repeated != 0 {
		t.Fatalf("first failure: log=%v repeated=%d, want log with 0", log, repeated)
	}
	for i := 0; i < 42; i++ {
		advance(time.Second)
		if log, _ := limiter.allow(key); log {
			t.Fatalf("repeat %d inside the window logged", i)
		}
	}
	advance(20 * time.Second) // 62s after the first line
	log, repeated := limiter.allow(key)
	if !log || repeated != 42 {
		t.Fatalf("after the window: log=%v repeated=%d, want log with 42", log, repeated)
	}
	if log, _ := limiter.allow(key); log {
		t.Fatal("the new window must suppress again")
	}
}

func TestOpenFailureLimiterKeysAreIndependent(t *testing.T) {
	clock, _ := fakeClock(time.Date(2026, 12, 19, 18, 33, 0, 0, time.UTC))
	limiter := &openFailureLimiter{now: clock}

	if log, _ := limiter.allow("gateway|a.example:443"); !log {
		t.Fatal("first target must log")
	}
	if log, _ := limiter.allow("gateway|b.example:443"); !log {
		t.Fatal("a different target must log")
	}
	if log, _ := limiter.allow("port|a.example:21117"); !log {
		t.Fatal("a different kind to the same target must log")
	}
	if log, _ := limiter.allow("gateway|a.example:443"); log {
		t.Fatal("the same key inside the window must not log")
	}
}

func TestOpenFailureLimiterClearTarget(t *testing.T) {
	clock, _ := fakeClock(time.Date(2026, 12, 19, 18, 33, 0, 0, time.UTC))
	limiter := &openFailureLimiter{now: clock}

	limiter.allow("gateway|a.example:443")
	limiter.allow("gateway|a.example:443")
	limiter.clearTarget("a.example:443")
	if log, repeated := limiter.allow("gateway|a.example:443"); !log || repeated != 0 {
		t.Fatalf("after a success the next failure logs fresh: log=%v repeated=%d", log, repeated)
	}
	limiter.allow("gateway|b.example:443")
	limiter.clearTarget("a.example:443")
	if log, _ := limiter.allow("gateway|b.example:443"); log {
		t.Fatal("clearing one target must not clear another")
	}
}

func TestOpenFailureLimiterCapDropsCounts(t *testing.T) {
	clock, _ := fakeClock(time.Date(2026, 12, 19, 18, 33, 0, 0, time.UTC))
	limiter := &openFailureLimiter{now: clock}

	for i := 0; i < maxOpenFailureEntries; i++ {
		limiter.allow(fmt.Sprintf("gateway|host%d.example:443", i))
	}
	if log, _ := limiter.allow("gateway|one-more.example:443"); !log {
		t.Fatal("the failure past the cap must log")
	}
	if len(limiter.entries) > maxOpenFailureEntries {
		t.Fatalf("entries grew past the cap: %d", len(limiter.entries))
	}
}

func TestOpenFailureKeyClasses(t *testing.T) {
	gateway := &proxyConnectHTTPError{statusCode: http.StatusBadGateway, status: "502 Bad Gateway"}
	if key := openFailureKey("example.com:443", gateway); key != "gateway|example.com:443" {
		t.Fatalf("502 on 443: %q", key)
	}
	if key := openFailureKey("example.com:21117", gateway); key != "port|example.com:21117" {
		t.Fatalf("502 on a refused port: %q", key)
	}
	timeout := &tunnelOpenTimeoutError{timeout: 15 * time.Second}
	if key := openFailureKey("example.com:443", timeout); key != "timeout|example.com:443" {
		t.Fatalf("open timeout: %q", key)
	}
	if key := openFailureKey("example.com:443", errors.New("boom")); key != "other|example.com:443" {
		t.Fatalf("other error: %q", key)
	}
}

func TestRepeatedSuffix(t *testing.T) {
	if repeatedSuffix(0) != "" {
		t.Fatal("no repeats, no suffix")
	}
	if got := repeatedSuffix(7); got != " (repeated 7 more times in the last minute)" {
		t.Fatalf("suffix: %q", got)
	}
}
