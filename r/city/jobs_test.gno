package city

import (
	"strconv"
	"strings"
	"testing"
	"time"

	cfg "gno.land/p/dev/citycfg"
	"gno.land/p/dev/jobmath"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/credits"
)

// claim holds the arguments of one CompleteJob call.
type claim struct {
	job, car             string
	run, dest            int64
	start, end, distance int64
}

// at sets the chain's block time.
func at(t int64) {
	ctx := testing.GetContext()
	ctx.Time = time.Unix(t, 0)
	testing.SetContext(ctx)
}

// join registers a new player at time t and returns the address.
func join(cur realm, t int64, name string) address {
	addr := testutils.TestAddress(name)
	at(t)
	testing.SetOriginCaller(addr)
	Register(cross(cur), name)
	return addr
}

// honest returns a valid 60-second bread claim starting at start, for the
// player's next run in that epoch.
func honest(who address, start int64) claim {
	epoch := jobmath.EpochOf(start)
	run := getPlayer(who).runsOf("bread").runsIn(epoch)
	dest := Destination(who, "bread", epoch, run)
	return claim{"bread", cars.StarterOf(who), run, dest, start, start + 60, cfg.BreadDistances()[dest]}
}

// submit sends claim c as a wallet call from who, at block time t.
func submit(cur realm, who address, t int64, c claim) int64 {
	at(t)
	testing.SetOriginCaller(who)
	return CompleteJob(cross(cur), c.job, c.car, c.run, c.dest, c.start, c.end, c.distance)
}

// refused checks that claim c is rejected with the error text want, and that
// it paid nothing.
func refused(cur realm, t *testing.T, want string, who address, now int64, c claim, label string) {
	t.Helper()
	before := credits.BalanceOf(who)
	uassert.AbortsContains(t, cur, want, func() { submit(cur, who, now, c) }, label)
	uassert.Equal(t, before, credits.BalanceOf(who), label)
}

func TestBreadRunPays(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700000)
	p := join(cur, s, "pay_p")

	c := honest(p, s+10)
	paid := submit(cur, p, s+75, c)
	uassert.Equal(t, int64(200), paid) // nobody worked last epoch: ceiling
	uassert.Equal(t, int64(200), credits.BalanceOf(p))

	next := strconv.FormatInt(Destination(p, "bread", 700000, 1), 10)
	uassert.True(t, strings.Contains(Player(p), `"licences":[],"lastJobEnd":`+strconv.FormatInt(s+70, 10)+
		`,"jobs":{"bread":{"runs":1,"cap":6,"nextRun":1,"rate":200,"destination":`+next+`}},"epoch":700000,`))
	uassert.Equal(t, `{"epoch":700000,"epochEndsAt":1260001800,"now":1260000075,"jobs":[{"id":"bread","rate":200,"cap":6,`+
		`"workersThisEpoch":1,"workersLastEpoch":0,"licence":"","bodies":["van","hatch"],"premium":false,"minSeconds":30,`+
		`"destinations":8,"distances":[400,550,700,850,1000,1200,1400,1600]}]}`, JobBoard())
	uassert.True(t, strings.Contains(Render(""), "pay_p finished a bread run for 200 credits"))
	uassert.True(t, strings.Contains(Render(""), "| bread | 200 | 6 | 1 | 0 |"))
}

// Every cheat starts from a valid claim and changes one thing.
func TestRejectedCheats(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700010)
	p := join(cur, s, "cheat_p")
	other := join(cur, s, "cheat_o")
	now := s + 1000
	valid := honest(p, s+900) // ends at s+960

	cases := []struct {
		label, want string
		change      func(c *claim)
	}{
		{"unknown job", "ERR_BAD_JOB", func(c *claim) { c.job = "piracy" }},
		{"unknown car", "ERR_NOT_FOUND", func(c *claim) { c.car = "99999" }},
		{"someone else's car", "ERR_NOT_OWNER", func(c *claim) { c.car = cars.StarterOf(other) }},
		{"skipped run counter", "ERR_RUN", func(c *claim) { c.run = 1 }},
		{"negative run counter", "ERR_RUN", func(c *claim) { c.run = -1 }},
		{"wrong destination", "ERR_DEST", func(c *claim) { c.dest = (c.dest + 1) % 8 }},
		{"destination out of range", "ERR_DEST", func(c *claim) { c.dest = 8 }},
		{"negative destination", "ERR_DEST", func(c *claim) { c.dest = -1 }},
		{"ends in the future", "endTime is in the future", func(c *claim) { c.end = now + 1 }},
		{"ends before it starts", "endTime must be after startTime", func(c *claim) { c.end = c.start - 1 }},
		{"submitted too late", "submitted too long after", func(c *claim) { c.start, c.end = s+600, s+699 }},
		{"too short", "the run was too short", func(c *claim) { c.end = c.start + 29 }},
		{"previous epoch", "did not start in the current epoch", func(c *claim) { c.start = s - 1 }},
		{"next epoch", "did not start in the current epoch", func(c *claim) { c.start = s + 1800 }},
		{"absurd start", "did not start in the current epoch", func(c *claim) { c.start = -1 << 63 }},
		{"not far enough", "ERR_DISTANCE: destination is at least", func(c *claim) { c.distance-- }},
		{"impossible speed", "ERR_DISTANCE: too far", func(c *claim) { c.distance = 60*90 + 1 }},
		{"absurd distance", "ERR_DISTANCE: too far", func(c *claim) { c.distance = 1<<63 - 1 }},
	}
	for _, tc := range cases {
		c := valid
		tc.change(&c)
		refused(cur, t, tc.want, p, now, c, tc.label)
	}

	stranger := testutils.TestAddress("cheat_x")
	refused(cur, t, "ERR_NOT_REGISTERED", stranger, now, valid, "not registered")

	// None of that counted as a run, and the untouched claim is still good.
	uassert.Equal(t, int64(200), submit(cur, p, now, valid))
	// Sending the same claim again is refused.
	refused(cur, t, "overlaps your previous run", p, now, valid, "replay")
}

func TestTimeLimitsAreInclusive(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700020)
	p := join(cur, s, "limit_p")

	c := honest(p, s) // starts on the first second of the epoch
	c.end = s + 30    // shortest allowed
	c.distance = 30 * 90
	submit(cur, p, c.end+300, c) // latest allowed submission, top speed

	c = honest(p, s+30) // starts exactly when the previous run ended
	c.end = s + 400
	submit(cur, p, c.end, c)

	c = honest(p, s+399)
	c.end = s + 460
	refused(cur, t, "overlaps your previous run", p, s+460, c, "one second of overlap")
}

// A run cannot start before the player registered.
func TestRunBeforeRegistration(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700030)
	p := join(cur, s+100, "early_p")
	refused(cur, t, "overlaps your previous run", p, s+160, honest(p, s+99), "started before registering")
	submit(cur, p, s+160, honest(p, s+100))
}

func TestCapAndCounterReset(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700040)
	p := join(cur, s, "cap_p")
	for i := int64(0); i < 6; i++ {
		start := s + i*60
		uassert.Equal(t, int64(200), submit(cur, p, start+60, honest(p, start)))
	}
	uassert.Equal(t, int64(1200), credits.BalanceOf(p))
	refused(cur, t, "ERR_CAP", p, s+420, honest(p, s+360), "seventh run")
	uassert.True(t, strings.Contains(Player(p), `"bread":{"runs":6,"cap":6,"nextRun":6,"rate":200,"destination":-1}`))

	// New epoch: the counter restarts at 0.
	s = jobmath.EpochStart(700041)
	c := honest(p, s)
	uassert.Equal(t, int64(0), c.run)
	submit(cur, p, s+60, c)
}

// The rate depends on how many different wallets worked in the epoch before,
// and stays the same for a whole epoch.
func TestEpochRolloverAndRate(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700050)
	a := join(cur, s, "roll_a")
	b := join(cur, s, "roll_b")
	c := join(cur, s, "roll_c")

	// Epoch 50: three workers. a works twice but counts once. The rate does
	// not move while they join.
	uassert.Equal(t, int64(200), submit(cur, a, s+60, honest(a, s)))
	uassert.Equal(t, int64(200), submit(cur, a, s+120, honest(a, s+60)))
	uassert.Equal(t, int64(200), submit(cur, b, s+120, honest(b, s)))
	uassert.Equal(t, int64(200), submit(cur, c, s+120, honest(c, s)))

	// Epoch 51: typical crowd last epoch, so base pay. Reads show it before
	// any transaction has settled the epoch.
	s = jobmath.EpochStart(700051)
	at(s)
	uassert.True(t, strings.Contains(JobBoard(), `"rate":100,"cap":6,"workersThisEpoch":0,"workersLastEpoch":3,`))
	uassert.Equal(t, int64(100), submit(cur, a, s+60, honest(a, s)))
	uassert.True(t, strings.Contains(JobBoard(), `"rate":100,"cap":6,"workersThisEpoch":1,"workersLastEpoch":3,`))

	// Epoch 52: one worker last epoch.
	s = jobmath.EpochStart(700052)
	uassert.Equal(t, int64(173), submit(cur, b, s+60, honest(b, s)))

	// Epoch 54: epoch 53 was empty, so the worker of epoch 52 is forgotten.
	s = jobmath.EpochStart(700054)
	uassert.Equal(t, int64(200), submit(cur, b, s+60, honest(b, s)))
}

// A run that crosses an epoch boundary is refused (the last second counts).
func TestRunAcrossBoundary(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700061)
	p := join(cur, s-600, "edge_p")
	refused(cur, t, "did not start in the current epoch", p, s+59, honest(p, s-1), "crosses the boundary")
	submit(cur, p, s-1, honest(p, s-61)) // ends and lands on the last second
	submit(cur, p, s+60, honest(p, s))
}

func TestSetParam(cur realm, t *testing.T) {
	admin := address(cfg.Admin)
	s := jobmath.EpochStart(700070)
	p := join(cur, s, "param_p")
	submit(cur, p, s+60, honest(p, s)) // one worker: next epoch pays 173

	testing.SetOriginCaller(p)
	uassert.AbortsContains(t, cur, "ERR_FORBIDDEN", func() { SetParam(cross(cur), "bread.base", 150) })

	bad := []struct {
		key   string
		value int64
		want  string
	}{
		{"bread.colour", 1, "ERR_BAD_PARAM"},
		{"piracy.base", 1, "ERR_BAD_PARAM"},
		{"epoch.seconds", 1, "ERR_BAD_PARAM"},
		{"car.tank.price", 5, "ERR_BAD_PARAM"},
		{"", 1, "ERR_BAD_PARAM"},
		{"bread.base", 39, "floor <= base <= ceiling"},
		{"bread.base", 201, "floor <= base <= ceiling"},
		{"bread.floor", 101, "floor <= base <= ceiling"},
		{"bread.ceiling", 99, "floor <= base <= ceiling"},
		{"bread.floor", 0, "ERR_LIMIT"},
		{"bread.ceiling", 10001, "ERR_LIMIT"},
		{"bread.typical", 0, "ERR_LIMIT"},
		{"bread.typical", 1001, "ERR_LIMIT"},
		{"bread.cap", 0, "ERR_LIMIT"},
		{"bread.cap", 51, "ERR_LIMIT"},
		{"car.hatch.price", 0, "ERR_LIMIT"},
		{"car.hatch.price", 1000001, "ERR_LIMIT"},
	}
	before := Params()
	for _, b := range bad {
		testing.SetOriginCaller(admin)
		uassert.AbortsContains(t, cur, b.want, func() { SetParam(cross(cur), b.key, b.value) }, b.key)
	}
	uassert.Equal(t, before, Params())
	uassert.Equal(t, `{"bread.base":100,"bread.cap":6,"bread.ceiling":200,"bread.floor":40,"bread.typical":3,`+
		`"car.van.price":300,"car.hatch.price":600,"car.muscle.price":2500,"car.supercar.price":8000}`, before)

	// In a new epoch that nobody has settled yet, a pay change must not touch
	// the current epoch; a cap change applies at once.
	s = jobmath.EpochStart(700071)
	at(s)
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "bread.ceiling", 400)
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "bread.base", 200)
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "bread.cap", 1)
	uassert.Equal(t, int64(173), submit(cur, p, s+60, honest(p, s)))
	refused(cur, t, "ERR_CAP", p, s+120, honest(p, s+60), "new cap")
	s = jobmath.EpochStart(700072)
	uassert.Equal(t, int64(346), submit(cur, p, s+60, honest(p, s))) // 200 * 1.732

	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "car.hatch.price", 650)
	uassert.Equal(t, int64(650), cars.ModelPrice("hatch"))
	uassert.True(t, strings.Contains(Render(""), "admin changed car.hatch.price from 600 to 650"))
	uassert.True(t, strings.Contains(Render(""), "admin changed bread.base from 100 to 200"))

	// Put the starting values back for other tests.
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "bread.base", 100)
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "bread.ceiling", 200)
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "bread.cap", 6)
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "car.hatch.price", 600)
	uassert.Equal(t, before, Params())
}
