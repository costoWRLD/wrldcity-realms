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

// Tier ladders: upgrades go one step at a time and stop at the model max.
func TestTierLadders(cur realm, t *testing.T) {
	cases := []struct {
		model string
		want  string // tiers reached by successive upgrades
	}{
		{"van", "C"},
		{"hatch", "B"},
		{"muscle", "A"},
		{"supercar", ""},
	}
	for _, tc := range cases {
		c := mustCar(mint(bob, mustModel(tc.model), true))
		got := ""
		for next := nextTier(c); next != ""; next = nextTier(c) {
			got += next
			c.Tier = next // what Promote does after its checks
		}
		uassert.Equal(t, tc.want, got, tc.model)
	}
}

func TestAddModelAdminOnly(cur realm, t *testing.T) {
	admin := address(cfg.Admin)

	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() {
		AddModel(cross(cur), "minibus", "minibus", false, true, "C", "B", 3000)
	})

	testing.SetOriginCaller(admin)
	uassert.AbortsContains(t, cur, "ERR_EXISTS", func() {
		AddModel(cross(cur), "van", "van", false, false, "D", "C", 300)
	})
	bad := []func(){
		func() { AddModel(cross(cur), "Bad-Id", "minibus", false, false, "C", "B", 10) },  // id chars
		func() { AddModel(cross(cur), "boat", "boat", false, false, "C", "B", 10) },       // body
		func() { AddModel(cross(cur), "minibus", "minibus", false, false, "B", "C", 10) }, // max below base
		func() { AddModel(cross(cur), "minibus", "minibus", false, false, "E", "A", 10) }, // unknown tier
		func() { AddModel(cross(cur), "minibus", "minibus", false, false, "C", "B", 0) },  // price
	}
	for i, f := range bad {
		testing.SetOriginCaller(admin)
		uassert.AbortsContains(t, cur, "ERR_BAD_ARG", f, ufmtInt(i))
	}

	testing.SetOriginCaller(admin)
	AddModel(cross(cur), "minibus", "minibus", false, true, "C", "B", 3000)
	uassert.Equal(t, `{"id":"minibus","body":"minibus","raceEligible":false,"premiumSeating":true,"baseTier":"C","maxTier":"B","price":3000}`, Model("minibus"))
	uassert.True(t, strings.HasSuffix(Models(), `"price":3000}]`))
}

func ufmtInt(i int) string { return "case " + string(rune('0'+i)) }

func TestAdminHandover(cur realm, t *testing.T) {
	first := Admin()
	uassert.Equal(t, cfg.Admin, first.String())
	uassert.Equal(t, "", PendingAdmin().String())

	// Nobody can accept when nothing is proposed, not even the admin.
	for _, who := range []address{alice, first} {
		testing.SetOriginCaller(who)
		uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { AcceptAdmin(cross(cur)) })
	}

	// Only the admin can propose, and only a valid, different address.
	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { ProposeAdmin(cross(cur), alice) })
	testing.SetOriginCaller(first)
	uassert.AbortsContains(t, cur, "ERR_BAD_ARG", func() { ProposeAdmin(cross(cur), address("g1nonsense")) })
	testing.SetOriginCaller(first)
	uassert.AbortsContains(t, cur, "ERR_BAD_ARG", func() { ProposeAdmin(cross(cur), first) })

	// A cancelled or replaced proposal cannot be accepted.
	testing.SetOriginCaller(first)
	ProposeAdmin(cross(cur), alice)
	testing.SetOriginCaller(first)
	ProposeAdmin(cross(cur), address(""))
	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { AcceptAdmin(cross(cur)) })
	testing.SetOriginCaller(first)
	ProposeAdmin(cross(cur), alice)
	testing.SetOriginCaller(first)
	ProposeAdmin(cross(cur), bob)
	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { AcceptAdmin(cross(cur)) })
	uassert.Equal(t, first.String(), Admin().String())
	uassert.True(t, strings.Contains(Render(""), "Proposed next admin: `"+bob.String()))

	// Accept, then hand the role back.
	testing.SetOriginCaller(bob)
	AcceptAdmin(cross(cur))
	uassert.Equal(t, bob.String(), Admin().String())
	testing.SetOriginCaller(bob)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { AcceptAdmin(cross(cur)) }) // used up
	testing.SetOriginCaller(first)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { ProposeAdmin(cross(cur), alice) })
	testing.SetOriginCaller(bob)
	ProposeAdmin(cross(cur), first)
	testing.SetOriginCaller(first)
	AcceptAdmin(cross(cur))
	uassert.Equal(t, first.String(), Admin().String())
}
