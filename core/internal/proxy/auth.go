package proxy

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/ClxybyCloner/ClxyProPc/core/internal/fxa"
	"github.com/ClxybyCloner/ClxyProPc/core/internal/logx"
)

const oauthRefreshLead = 2 * time.Minute

// refreshRuntimeAuth refreshes the OAuth token directly, and when that
// fails for a reason retrying could fix and via is set (a transport
// through the live upstream session), once more through the session: the
// direct control-plane route can be dead while a TUN runs, and a renewal
// that cannot refresh dies with the access token.
func refreshRuntimeAuth(ctx context.Context, auth *runtimeAuth, via http.RoundTripper) (*runtimeAuth, error) {
	if auth == nil || auth.Token == nil || auth.Token.RefreshToken == "" {
		return nil, fmt.Errorf("no refresh token available")
	}
	token, err := fxa.RefreshToken(fxa.WithRequestTimeout(ctx, APIRequestTimeout), auth.Token.RefreshToken)
	if err != nil && via != nil && !errors.Is(err, fxa.ErrReauthRequired) && ctx.Err() == nil {
		var viaErr error
		token, viaErr = fxa.RefreshTokenVia(fxa.WithRequestTimeout(ctx, APIRequestTimeout), auth.Token.RefreshToken, via)
		if viaErr != nil {
			logx.Warn("OAuth refresh through the upstream session also failed err=%s", logx.Err(viaErr))
			return nil, err
		}
		logx.Info("OAuth token refreshed through the upstream session; the direct route failed err=%s", logx.Err(err))
		err = nil
	}
	if err != nil {
		return nil, err
	}
	refreshed := &runtimeAuth{Token: token, ObtainedAt: time.Now(), persist: auth.persist, accountID: auth.accountID}
	if err := refreshed.save(); err != nil {
		logx.Warn("saving refreshed tokens failed: %v", err)
	}
	return refreshed, nil
}

// FreshRuntimeAuth returns auth when its access token is still valid and a
// refreshed auth otherwise.
func FreshRuntimeAuth(ctx context.Context, auth *runtimeAuth, via http.RoundTripper) (*runtimeAuth, error) {
	if auth.accessTokenValid(time.Now()) {
		return auth, nil
	}
	if auth == nil || auth.Token == nil || auth.Token.RefreshToken == "" {
		return nil, fmt.Errorf("%w: no refresh token stored", fxa.ErrReauthRequired)
	}
	return refreshRuntimeAuth(ctx, auth, via)
}

type runtimeAuth struct {
	Token      *fxa.TokenResponse
	ObtainedAt time.Time

	// persist stores refreshed credentials in the account store.
	persist func(*runtimeAuth) error
	// accountID names the stored account in multi-account mode.
	accountID string
}

// save persists the credentials where they were loaded from; auths
// without a store (tests) are kept in memory only.
func (a *runtimeAuth) save() error {
	if a.persist != nil {
		return a.persist(a)
	}
	return nil
}

func (a *runtimeAuth) accessTokenValid(now time.Time) bool {
	if a == nil || a.Token == nil || a.Token.AccessToken == "" {
		return false
	}
	expiry := a.ObtainedAt.Add(time.Duration(a.Token.ExpiresIn) * time.Second)
	return now.Before(expiry.Add(-oauthRefreshLead))
}
