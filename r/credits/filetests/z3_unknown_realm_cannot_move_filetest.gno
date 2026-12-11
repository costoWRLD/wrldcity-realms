// PKGPATH: gno.land/r/evil/thief
package thief

// An unknown realm can neither mint nor move anyone's credits.

import (
	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/credits"
)

func main(cur realm) {
	credits.Move(cross(cur), testutils.TestAddress("alice"), cur.Address(), 1)
}

// Error:
// ERR_FORBIDDEN: only game realms may move credits
