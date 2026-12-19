package proxy

import (
	"errors"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"time"
)

// openFailureLimiter keeps a retrying program's repeated tunnel-open
// failures from flooding the log (one app hammering a dead target made
// hundreds of identical WARN lines and pushed the useful ones out of
// the log tab). The first failure of a kind to a target logs at once;
// repeats within a minute are only counted; the next failure after the
// minute logs again, carrying the count. A success to the target
// forgets its counts, so a fresh failure after a recovery logs at once.
type openFailureLimiter struct {
	mu      sync.Mutex
	now     func() time.Time
	entries map[string]*openFailureEntry
}

type openFailureEntry struct {
	windowStart time.Time
	suppressed  int
}

const (
	openFailureWindow     = time.Minute
	maxOpenFailureEntries = 512
)

// allow reports whether this failure logs now, and how many repeats
// since the last line for this key it stands for.
func (l *openFailureLimiter) allow(key string) (bool, int) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.entries == nil {
		l.entries = make(map[string]*openFailureEntry)
	}
	now := time.Now()
	if l.now != nil {
		now = l.now()
	}
	entry := l.entries[key]
	if entry == nil {
		if len(l.entries) >= maxOpenFailureEntries {
			// A flood of distinct targets: drop the counts rather
			// than grow without bound; every failure logs again
			// until the map refills.
			l.entries = make(map[string]*openFailureEntry)
		}
		l.entries[key] = &openFailureEntry{windowStart: now}
		return true, 0
	}
	if now.Sub(entry.windowStart) >= openFailureWindow {
		suppressed := entry.suppressed
		entry.windowStart = now
		entry.suppressed = 0
		return true, suppressed
	}
	entry.suppressed++
	return false, 0
}

// clearTarget forgets every failure kind recorded for target (it just
// connected, so its next failure is news again).
func (l *openFailureLimiter) clearTarget(target string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	suffix := "|" + target
	for key := range l.entries {
		if strings.HasSuffix(key, suffix) {
			delete(l.entries, key)
		}
	}
}

// openFailureKey names a failure by its kind and target, so different
// targets and different kinds never suppress each other.
func openFailureKey(target string, err error) string {
	class := "other"
	var timeoutErr *tunnelOpenTimeoutError
	var connectErr *proxyConnectHTTPError
	switch {
	case portRefused(target, err):
		class = "port"
	case errors.As(err, &connectErr) && connectErr.statusCode == http.StatusBadGateway:
		class = "gateway"
	case errors.As(err, &timeoutErr):
		class = "timeout"
	}
	return class + "|" + target
}

// repeatedSuffix is the log tail for a line standing for suppressed
// repeats ("" when it stands for none).
func repeatedSuffix(repeated int) string {
	if repeated <= 0 {
		return ""
	}
	return fmt.Sprintf(" (repeated %d more times in the last minute)", repeated)
}
