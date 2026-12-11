package credits

import (
	"chain"
	"testing"

	cfg "gno.land/p/dev/citycfg"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
)

func TestMetadata(cur realm, t *testing.T) {
	uassert.Equal(t, "City Credits", Name())
	uassert.Equal(t, "CRED", Symbol())
	uassert.Equal(t, 0, Decimals())
	uassert.Equal(t, chain.PackageAddress(cfg.CityPath), Treasury())
}

// Wallets (user realms) can never mint or move credits.
// Realm-to-realm permissions are covered by filetests/, which run as the
// city, market or an unknown realm.
func TestUsersCannotMintOrMove(cur realm, t *testing.T) {
	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { Mint(cross(cur), alice, 100) })
	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { Move(cross(cur), alice, bob, 1) })
	uassert.Equal(t, int64(0), TotalSupply())
}

func TestRender(cur realm, t *testing.T) {
	out := Render("")
	uassert.True(t, len(out) > 0)
}
