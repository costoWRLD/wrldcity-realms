// PKGPATH: gno.land/r/dev/market
package market

import (
	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
)

func main(cur realm) {
	cars.MintStarter(cross(cur), testutils.TestAddress("alice"))
}

// Error:
// ERR_FORBIDDEN: only game realms may change cars
