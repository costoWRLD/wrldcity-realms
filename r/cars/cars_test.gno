package cars

import (
	"strings"
	"testing"

	cfg "gno.land/p/dev/citycfg"
	"gno.land/p/nt/grc721/v0"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
)

func TestSeededModels(cur realm, t *testing.T) {
	uassert.Equal(t, `{"id":"van","body":"van","raceEligible":false,"premiumSeating":false,"baseTier":"D","maxTier":"C","price":300}`, Model("van"))
	uassert.True(t, strings.Contains(Model("hatch"), `"price":600`))
	uassert.True(t, strings.Contains(Model("muscle"), `"premiumSeating":true`))
	uassert.True(t, strings.Contains(Model("supercar"), `"baseTier":"A","maxTier":"A","price":8000`))
	uassert.True(t, strings.HasPrefix(Models(), `[{"id":"van"`))
	uassert.PanicsContains(t, cur, "ERR_NOT_FOUND", func() { Model("minibus") })
}

func TestUsersCannotMintStarter(cur realm, t *testing.T) {
	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { MintStarter(cross(cur), alice) })
	uassert.Equal(t, "[]", CarsOf(alice))
}

// The GRC721 hook refuses to move a non-transferable car, even when the
// ledger is used directly (a backstop behind the realm's own checks).
func TestStarterLockedAtLedgerLevel(cur realm, t *testing.T) {
	id := mint(bob, mustModel(cfg.StarterModel), false)
	uassert.PanicsContains(t, cur, "ERR_NOT_TRANSFERABLE", func() {
		ledger.TransferFrom(bob, bob, alice, grc721.TokenID(id))
	})
	uassert.Equal(t, bob, OwnerOf(id))

	// A transferable car can move at ledger level (the realm's Transfer, added
	// in step 2, keeps the Owner field and index in sync).
	id2 := mint(bob, mustModel(cfg.ModelHatch), true)
	uassert.NoError(t, ledger.TransferFrom(bob, bob, alice, grc721.TokenID(id2)))
}

func TestCarJSONAndOwnerIndex(cur realm, t *testing.T) {
	carol := testutils.TestAddress("carol")
	a := mint(carol, mustModel(cfg.ModelVan), false)
	b := mint(carol, mustModel(cfg.ModelMuscle), true)
	uassert.Equal(t, `{"id":"`+a+`","model":"van","body":"van","owner":"`+carol.String()+`","tier":"D","maxTier":"C","transferable":false,"listed":false,"raceEligible":false,"premiumSeating":false}`, Car(a))
	ids := CarIDsOf(carol)
	uassert.Equal(t, 2, len(ids))
	uassert.Equal(t, a, ids[0])
	uassert.Equal(t, b, ids[1])
	uassert.True(t, strings.Contains(CarsOf(carol), `"model":"muscle"`))
	owner, body, premium, tier, transferable, listed := Info(b)
	uassert.Equal(t, carol, owner)
	uassert.Equal(t, "muscle", body)
	uassert.True(t, premium)
	uassert.Equal(t, "B", tier)
	uassert.True(t, transferable)
	uassert.False(t, listed)
	uassert.PanicsContains(t, cur, "ERR_NOT_FOUND", func() { Car("999") })
}

func TestRender(cur realm, t *testing.T) {
	uassert.True(t, strings.Contains(Render(""), "| supercar | supercar | A–A |"))
	uassert.Equal(t, "# Car not found\n", Render("car/nope"))
}
