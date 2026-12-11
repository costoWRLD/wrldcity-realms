// PKGPATH: gno.land/r/evil/bot
package bot

// Another realm cannot register on behalf of a player: Register requires a
// direct wallet call.

import "gno.land/r/dev/city"

func main(cur realm) {
	city.Register(cross(cur), "botname")
}

// Error:
// ERR_NOT_USER: must be called directly from a wallet
