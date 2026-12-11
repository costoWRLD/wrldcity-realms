// PKGPATH: gno.land/r/dev/city
package city

import (
	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
)

func main(cur realm) {
	alice := testutils.TestAddress("alice")
	cars.MintStarter(cross(cur), alice)
	cars.MintStarter(cross(cur), alice)
}

// Error:
// ERR_EXISTS: address already has a starter car
