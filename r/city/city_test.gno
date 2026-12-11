package city

// Tests call testing.SetOriginCaller(addr) directly (not from a helper):
// it makes the next cross(cur) call look like a direct wallet call from addr.

import (
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/r/dev/cars"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
	carol = testutils.TestAddress("carol")
)

func TestRegisterGrantsStarterVan(cur realm, t *testing.T) {
	uassert.False(t, IsRegistered(alice))

	testing.SetOriginCaller(alice)
	carID := Register(cross(cur), "amina")

	uassert.True(t, IsRegistered(alice))
	uassert.Equal(t, "amina", NameOf(alice))
	uassert.Equal(t, alice.String(), AddressOf("amina"))

	// The starter car: a D-tier van owned by alice, not transferable.
	uassert.Equal(t, alice, cars.OwnerOf(carID))
	owner, body, premium, tier, transferable, listed := cars.Info(carID)
	uassert.Equal(t, alice, owner)
	uassert.Equal(t, "van", body)
	uassert.False(t, premium)
	uassert.Equal(t, "D", tier)
	uassert.False(t, transferable)
	uassert.False(t, listed)
	uassert.Equal(t, carID, cars.StarterOf(alice))

	snap := Player(alice)
	uassert.True(t, strings.HasPrefix(snap, `{"registered":true,"address":"`+alice.String()+`","name":"amina",`))
	uassert.True(t, strings.Contains(snap, `"balance":0,"starterCar":"`+carID+`","cars":[{"id":"`+carID+`","model":"van"`))
	uassert.True(t, strings.Contains(Render(""), "amina joined the city"))
}

func TestRegisterOnlyOnce(cur realm, t *testing.T) {
	testing.SetOriginCaller(bob)
	Register(cross(cur), "baraka")
	testing.SetOriginCaller(bob)
	uassert.AbortsContains(t, cur, "ERR_REGISTERED", func() { Register(cross(cur), "baraka2") })
	// Still exactly one car.
	uassert.Equal(t, 1, len(cars.CarIDsOf(bob)))
}

func TestNameRules(cur realm, t *testing.T) {
	bad := []string{"", "ab", "seventeen_chars_x", "Amina", "has space", "dash-name", "émile", "a|b"}
	for _, n := range bad {
		testing.SetOriginCaller(carol)
		uassert.AbortsContains(t, cur, "ERR_BAD_NAME", func() { Register(cross(cur), n) }, n)
	}
	uassert.False(t, IsRegistered(carol))

	// Taken (registered by alice in an earlier test, or now).
	testing.SetOriginCaller(alice)
	if !IsRegistered(alice) {
		Register(cross(cur), "amina")
	}
	testing.SetOriginCaller(carol)
	uassert.AbortsContains(t, cur, "ERR_NAME_TAKEN", func() { Register(cross(cur), "amina") })

	testing.SetOriginCaller(carol)
	Register(cross(cur), "chiku_99")
	uassert.Equal(t, "chiku_99", NameOf(carol))
}

func TestUnregisteredSnapshot(cur realm, t *testing.T) {
	dan := testutils.TestAddress("dan")
	uassert.True(t, strings.HasPrefix(Player(dan), `{"registered":false,"address":"`+dan.String()+`","epoch":`))
	uassert.Equal(t, "", NameOf(dan))
	uassert.Equal(t, "", AddressOf("nobody"))
}
