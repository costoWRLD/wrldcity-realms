// PKGPATH: gno.land/r/dev/city
package city

// The city realm mints one free starter van per address: D tier, not
// transferable.

import (
	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
)

func main(cur realm) {
	alice := testutils.TestAddress("alice")
	id := cars.MintStarter(cross(cur), alice)
	println(id, cars.StarterOf(alice))
	println(cars.Car(id))
}

// Output:
// 1 1
// {"id":"1","model":"van","body":"van","owner":"g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh","tier":"D","maxTier":"C","transferable":false,"listed":false,"raceEligible":false,"premiumSeating":false}
