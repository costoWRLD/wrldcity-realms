// PKGPATH: gno.land/r/test/play
package play

// Two collectors with many cars: each keeps exactly one starter, also when the
// cars fill several tree nodes and some of them change hands.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
)

func main(cur realm) {
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	cars.MintStarter(cross(cur), alice) // 1
	cars.MintStarter(cross(cur), bob)   // 2
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	for i := 0; i < 20; i++ { // 3..22, alternating
		cars.MintNew(cross(cur), alice, "hatch")
		cars.MintNew(cross(cur), bob, "hatch")
	}
	cars.Transfer(cross(cur), alice, bob, "3")
	cars.Transfer(cross(cur), alice, bob, "11")
	println(cars.StarterOf(alice), cars.StarterOf(bob), cars.StarterOf(testutils.TestAddress("eve")) == "")
	println(len(cars.CarIDsOf(alice)), len(cars.CarIDsOf(bob)), cars.TotalCars())
	println(cars.CarIDsOf(bob)[:6])
	println(cars.OwnerOf("11") == bob, cars.OwnerOf("42") == bob)

	// Carol joins last and buys an older car: its id sorts before her starter.
	carol := testutils.TestAddress("carol")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	cars.MintStarter(cross(cur), carol) // 43
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	cars.Transfer(cross(cur), bob, carol, "4")
	println(cars.CarIDsOf(carol), cars.StarterOf(carol))

	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	cars.MintStarter(cross(cur), bob)
}

// Output:
// 1 2 true
// 19 23 42
// slice[("2" string),("3" string),("4" string),("6" string),("8" string),("10" string)]
// true true
// slice[("4" string),("43" string)] 43

// Error:
// ERR_EXISTS: address already has a starter car
