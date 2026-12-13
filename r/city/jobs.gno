package city

// Jobs: epochs, pay rates, caps and the checks made before paying a run.
//
// The realm cannot see how anyone drove. It checks that a claimed run is
// plausible: right wallet, right car, assigned destination, enough time for
// the distance, no overlapping runs, and a cap per epoch.

import (
	"strconv"
	"strings"

	cfg "gno.land/p/dev/citycfg"
	"gno.land/p/dev/jobmath"
	"gno.land/p/nt/avl/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/credits"
)

// jobDef holds the fixed rules of a job. Pay and cap are tunable and live in
// params ("<job>.base", "<job>.cap", ...).
type jobDef struct {
	id         string
	licence    string   // licence id required, "" for none
	bodies     []string // car body types allowed
	premium    bool     // needs a car with premium seating
	minSeconds int64
	distances  []int64 // metres to each destination; its length is the count
}

// jobState is the only per-job storage: counts for two epochs, never a list.
type jobState struct {
	epoch       int64 // the epoch the other fields describe
	workers     int64 // unique wallets paid for this job this epoch
	prevWorkers int64 // the same, for the epoch before
	rate        int64 // pay per run, frozen for the whole epoch
}

// jobRuns counts one player's paid runs of one job in one epoch. It is
// overwritten when the epoch changes, so it never grows.
type jobRuns struct {
	epoch int64
	runs  int64
}

// runsIn returns the number of runs paid in epoch e.
func (r *jobRuns) runsIn(e int64) int64 {
	if r == nil || r.epoch != e {
		return 0
	}
	return r.runs
}

var (
	jobDefs = []*jobDef{
		{
			id:         cfg.JobBread,
			bodies:     []string{cars.BodyVan, cars.BodyHatch},
			minSeconds: cfg.BreadMinSeconds,
			distances:  cfg.BreadDistances(),
		},
	}
	jobStates avl.Tree // job id -> *jobState
)

// ---------------------------------------------------------------------------
// Writes (player-signed)

// CompleteJob claims the pay for one finished run and returns the credits paid.
//
//	job        job id, e.g. "bread"
//	carId      the car used; the caller must own it
//	run        the caller's run counter for this job and epoch: 0, 1, 2, ...
//	dest       destination index, as derived by jobmath.Destination
//	startTime  when the run started (Unix seconds, chain time)
//	endTime    when it ended
//	distance   metres driven
//
// The pay is the job's rate for the epoch, whatever car was used.
func CompleteJob(cur realm, job, carId string, run, dest, startTime, endTime, distance int64) int64 {
	caller := requireUser(cur)
	p := getPlayer(caller)
	if p == nil {
		panic("ERR_NOT_REGISTERED: register in the city first")
	}
	def := mustJob(job)
	t := now()
	epoch := jobmath.EpochOf(t)

	checkCar(def, caller, carId)
	if def.licence != "" {
		// No job needs a licence yet; this keeps a misconfigured one closed.
		panic("ERR_NO_LICENCE: this job needs the " + def.licence + " licence")
	}
	checkTime(def, p, t, startTime, endTime)

	rec := p.runsOf(job)
	done := rec.runsIn(epoch)
	if done >= param(job+".cap") {
		panic("ERR_CAP: no " + job + " runs left this epoch")
	}
	if run != done {
		panic("ERR_RUN: expected run " + strconv.FormatInt(done, 10))
	}
	want := jobmath.Destination(caller.String(), job, epoch, run, int64(len(def.distances)))
	if dest != want {
		panic("ERR_DEST: assigned destination is " + strconv.FormatInt(want, 10))
	}
	checkDistance(def, dest, endTime-startTime, distance)

	// Everything is valid: record the run, then pay.
	st := settle(job, epoch)
	if done == 0 {
		st.workers++
	}
	p.jobs.Set(job, &jobRuns{epoch: epoch, runs: done + 1})
	p.lastJobEnd = endTime
	credits.Mint(cross(cur), caller, st.rate)
	logEvent(p.name + " finished a " + job + " run for " + strconv.FormatInt(st.rate, 10) + " credits")
	return st.rate
}

// ---------------------------------------------------------------------------
// Reads (anyone)

// Destination returns the destination index assigned to addr for one run. It
// is the same pure function CompleteJob uses, so a client can check its port.
func Destination(addr address, job string, epoch, run int64) int64 {
	return jobmath.Destination(addr.String(), job, epoch, run, int64(len(mustJob(job).distances)))
}

// JobBoard returns the current epoch's rate and rules for every job, as JSON.
func JobBoard() string {
	t := now()
	epoch := jobmath.EpochOf(t)
	parts := []string{}
	for _, def := range jobDefs {
		st := viewJob(def.id, epoch)
		parts = append(parts, "{"+
			jstr("id", def.id)+","+
			jint("rate", st.rate)+","+
			jint("cap", param(def.id+".cap"))+","+
			jint("workersThisEpoch", st.workers)+","+
			jint("workersLastEpoch", st.prevWorkers)+","+
			jstr("licence", def.licence)+","+
			`"bodies":["`+strings.Join(def.bodies, `","`)+`"],`+
			jbool("premium", def.premium)+","+
			jint("minSeconds", def.minSeconds)+","+
			jint("destinations", int64(len(def.distances)))+","+
			`"distances":[`+joinInts(def.distances)+"]}")
	}
	return "{" +
		jint("epoch", epoch) + "," +
		jint("epochEndsAt", jobmath.EpochEnd(epoch)) + "," +
		jint("now", t) + "," +
		`"jobs":[` + strings.Join(parts, ",") + "]}"
}

// ---------------------------------------------------------------------------
// Checks

func checkCar(def *jobDef, caller address, carId string) {
	owner, body, premium, _, _, _ := cars.Info(carId) // ERR_NOT_FOUND if unknown
	if owner != caller {
		panic("ERR_NOT_OWNER: you do not own car " + carId)
	}
	if !contains(def.bodies, body) {
		panic("ERR_BODY_TYPE: a " + body + " cannot do " + def.id + " runs")
	}
	if def.premium && !premium {
		panic("ERR_PREMIUM: this job needs premium seating")
	}
}

// checkTime rejects runs whose times are impossible. The start epoch is
// checked first, which also bounds startTime before any arithmetic on it.
func checkTime(def *jobDef, p *player, t, start, end int64) {
	if jobmath.EpochOf(start) != jobmath.EpochOf(t) {
		panic("ERR_TIME: the run did not start in the current epoch")
	}
	if end > t {
		panic("ERR_TIME: endTime is in the future (chain time is " + strconv.FormatInt(t, 10) + ")")
	}
	if end <= start {
		panic("ERR_TIME: endTime must be after startTime")
	}
	if t-end > cfg.MaxSubmitDelay {
		panic("ERR_TIME: submitted too long after the run ended")
	}
	if end-start < def.minSeconds {
		panic("ERR_TIME: the run was too short")
	}
	// lastJobEnd starts at the registration time, so this also rejects runs
	// that began before the player registered.
	if start < p.lastJobEnd {
		panic("ERR_TIME: the run overlaps your previous run")
	}
}

func checkDistance(def *jobDef, dest, seconds, distance int64) {
	if distance < def.distances[dest] {
		panic("ERR_DISTANCE: destination is at least " + strconv.FormatInt(def.distances[dest], 10) + " m away")
	}
	if distance > seconds*cfg.MaxSpeedMps {
		panic("ERR_DISTANCE: too far for the time taken")
	}
}

// ---------------------------------------------------------------------------
// Epoch settlement (lazy: nothing runs on a timer)

// rollJob returns st as it stands in epoch e. If e is a later epoch, the
// worker count moves to prevWorkers (0 if a whole epoch was skipped) and the
// new rate is computed from it. It changes nothing in storage.
func rollJob(id string, st jobState, e int64) jobState {
	if st.epoch == e {
		return st
	}
	prev := int64(0)
	if st.epoch == e-1 {
		prev = st.workers
	}
	return jobState{epoch: e, prevWorkers: prev, rate: currentRate(id, prev)}
}

// viewJob is the read-only version of settle.
func viewJob(id string, e int64) jobState {
	return rollJob(id, *mustState(id), e)
}

// settle stores the state of job id for epoch e, freezing its rate on the
// first write after a boundary, and returns the stored state.
func settle(id string, e int64) *jobState {
	st := mustState(id)
	if st.epoch != e {
		*st = rollJob(id, *st, e)
	}
	return st
}

func currentRate(id string, workers int64) int64 {
	return jobmath.Rate(param(id+".base"), param(id+".typical"), workers, param(id+".floor"), param(id+".ceiling"))
}

// ---------------------------------------------------------------------------
// Helpers

func (p *player) runsOf(job string) *jobRuns {
	v := p.jobs.Get(job)
	if v == nil {
		return nil
	}
	return v.(*jobRuns)
}

// playerJobsJSON returns the player's counters for every job this epoch.
// destination is the next run's destination, or -1 when the cap is reached.
func playerJobsJSON(addr address, p *player, epoch int64) string {
	parts := []string{}
	for _, def := range jobDefs {
		runs := p.runsOf(def.id).runsIn(epoch)
		limit := param(def.id + ".cap")
		dest := int64(-1)
		if runs < limit {
			dest = Destination(addr, def.id, epoch, runs)
		}
		parts = append(parts, strconv.Quote(def.id)+":{"+
			jint("runs", runs)+","+
			jint("cap", limit)+","+
			jint("nextRun", runs)+","+
			jint("rate", viewJob(def.id, epoch).rate)+","+
			jint("destination", dest)+"}")
	}
	return "{" + strings.Join(parts, ",") + "}"
}

func findJob(id string) *jobDef {
	for _, def := range jobDefs {
		if def.id == id {
			return def
		}
	}
	return nil
}

func mustJob(id string) *jobDef {
	def := findJob(id)
	if def == nil {
		panic("ERR_BAD_JOB: unknown job")
	}
	return def
}

func mustState(id string) *jobState {
	v := jobStates.Get(id)
	if v == nil {
		panic("ERR_BAD_JOB: unknown job")
	}
	return v.(*jobState)
}

func contains(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}

func joinInts(list []int64) string {
	parts := []string{}
	for _, n := range list {
		parts = append(parts, strconv.FormatInt(n, 10))
	}
	return strings.Join(parts, ",")
}
