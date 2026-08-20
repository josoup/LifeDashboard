# Life Dashboard — Working Spec (v4)

*Drafted 2026-08-20 from interview. Destination: `20-Projects/Life-Dashboard.md`*

## What this is

An **agentically iterating dashboard** — a system you feed information to, in whatever form it
arrives, that decides what that information means and reshapes itself around it.

You hand it a syllabus. It comes back with a course, a meeting pattern, fifteen deliverables, an
office-hours block, and a concept map. You forward it a coach's email. It proposes four practice
dates and a shoe-order deadline. You drop in a job description. It becomes an opportunity with a
soft window that starts competing for your attention against everything else.

Underneath all of it: Supabase as truth, a SwiftUI app as the surface, Claude in Cowork as the
brain that reads and writes it conversationally, and a study engine that turns deadlines into
actual understanding.

---

## Decisions locked

| Question | Decision |
|---|---|
| Source of truth | Supabase, referenceable from Obsidian |
| Vault relationship | Two-way — frontmatter edits flow back |
| Client | Native SwiftUI, iPhone / iPad / Mac |
| Home screen | Today timeline |
| Course data | **Syllabus parsing** — Moodle doesn't hold it |
| Document intake | First-class. Submit anything, model decides what it becomes |
| Email capture | Open-ended, no sender whitelist, over-capture + weekly prune |
| Email accounts | Both Haverford and personal |
| Track data | Parsed from inbox |
| Claude's access | Full write, prompted conversationally |
| Claude's surface | Cowork / Claude Code on Mac (no in-app chat) |
| Projects in scope | Deadlines **and** agent status |
| Study planning unit | Deliverables, backwards-planned from due dates |
| Study session shape | Generated agenda that ends in active recall |
| Knowledge model | Persistent per-concept confidence, decaying |
| Notability | Manual export when a lecture is worth capturing |
| Study model | DeepSeek, same as Brain of Hephaestus |
| Hephaestus | Shared data layer, separate apps |
| Sleep capture | Manual / inferred, one-tap confirm |
| Sleep rule | Tracked, never enforced |
| V1 | Read-only SwiftUI app over hand-seeded data |

---

## The intake pipeline

This is the heart of it. Email and documents are not separate systems — they're two sources
feeding one pipeline.

```
source (document | email | manual | future feed)
   ↓
capture       store original + extracted full text + generated summary
   ↓
interpret     model decides what this IS and what it implies
   ↓
propose       typed rows land in a review queue, never straight into truth
   ↓
approve       you accept, edit, or reject — weekly sweep
   ↓
commit        rows enter events / deliverables / concepts / people / opportunities
   ↓
provenance    every committed row links back to the source it came from
```

**Provenance is non-negotiable.** Every due date, every event, every concept must answer "where
did you get this?" with a link to the syllabus page or email thread it came from. Without it,
an over-capturing system becomes untrustworthy the first time it's wrong.

### What the interpreter produces

Not a fixed taxonomy — an open one that grows. Current types:

- `commitment` — dated, goes on the timeline
- `deliverable` — has a due date and effort
- `task` — undated action you owe someone
- `opportunity` — soft window: hackathons, internships, talks, grants, meetups
- `person` — who reached out, what they offered, what you owe them
- `fact` — room change, policy shift, password reset. No action, but findable later
- `idea` — a paper, tool, or technique worth remembering for a project
- `change` — modifies something already in the system

### Documents

Submit a syllabus, a PDF, a team schedule, a job description, meeting notes. The system:

1. Stores the original file
2. Extracts full text
3. Generates a summary
4. Files it in a browsable folder — **summary card by default, full text on click**
5. Runs it through the interpreter, which decides what it becomes: tables, due dates, to-dos,
   calendar additions, concept maps

Syllabi are the highest-value case and the reason Moodle automation is off the table. One
syllabus should yield: course record, meeting pattern and location, instructor and office hours,
every assignment and exam with dates and weights, the reading list, and a first-pass concept map
for the study engine.

### Email

No sender whitelist. Everything that isn't obviously transactional gets read and asked: does
this imply something to do, know, or remember?

Over-capture is the chosen failure mode. Anything plausibly relevant is extracted; you prune
weekly. The Aug 20 sweep is the argument for this — a Coffee & Code Philly AI agent hackathon on
Sept 20 at Pennovation was sitting inside traffic I'd have filtered as Meetup noise, and given
what you build it's more relevant than most of the athletics admin that made the cut.

Bulk senders aren't blocked, just ranked down. Both inboxes feed in.

---

## Data layer — Supabase

- `sources` — every document and email that entered the system. File, full text, summary, kind
- `extractions` — the proposal queue. Typed payload, confidence, status, `source_id`
- `courses` — code, title, term, meeting pattern, location, instructor, office hours
- `events` — the timeline. kind ∈ {class, practice, lift, meet, meeting, office_hours, study, admin}
- `deliverables` — assignments, exams, papers, project milestones. Course *or* project. due_at, weight, est_hours, status
- `materials` — readings, slides, Notability exports, Granola transcripts, vault notes
- `concepts` — per-course topic tree
- `deliverable_concepts` — **load-bearing join.** What lets deliverable-driven planning update a concept-level knowledge model
- `concept_state` — confidence, last_reviewed, decay, review count
- `study_sessions` / `recall_items` — agenda, performance, feeds `concept_state`
- `people` — who, context, what's owed
- `opportunities` — soft-window items with a decay
- `projects` / `project_milestones` / `agent_runs` — build work and orchestration status
- `sleep` — date, hours, source, `confidence` (confirmed vs inferred). Shared with Hephaestus
- `training_state` — read from the Brain of Hephaestus rolling doc, not recomputed here
- `vault_links` — row ↔ vault note path, `updated_at` on both sides

Every content table carries `source_id`.

---

## Brain

Same shape as Brain of Hephaestus: **deterministic facts first, model second.**

Compute in code — what's due, in what order, free hours between now and each due date, which
concepts each deliverable touches, current confidence on each. Hand that brief to DeepSeek, which
produces the agenda and recall items. Cache it.

The model never invents a deadline or a free hour. It only decides how to spend them.

Nightly generation, on-demand regeneration when something moves. Keep R1 off the interactive
path — it's slow.

---

## The study engine

The unit is the deliverable. The model underneath is conceptual.

1. **Backwards plan.** Problem set Thursday, exam in twelve days. Estimate effort, find hours
   around class, practice, meetings. Place sessions.
2. **Build the agenda.** Pull the actual materials — the reading, the slides, your Notability
   export, the Granola transcript from office hours — and generate something specific. Not
   "study orgo 90 min." Closer to: *read pp. 40–58; work problems 3–7; reconcile against
   Tuesday's notes where you flagged confusion on ring strain.*
3. **Close with recall.** Questions generated from your own materials. Misses update
   `concept_state`.
4. **Decay and resurface.** Confidence drops over time. Weak concepts get pulled forward,
   weighted by whether they appear on the next deliverable.

It plans against what's due, but it learns what you know. In September it's a smart calendar. By
November it knows the difference between material you've seen and material you have.

---

## V1 — read-only app over seeded data

1. Schema in Supabase, including `sources` and `extractions` from day one
2. Parse your actual fall syllabi as the first real intake test
3. Hand-seed the rest: practice pattern, Sept 1 team meeting, Sept 2 athletics meeting, Sept 11
   first practice, known deadlines
4. SwiftUI Today timeline + deliverable rail — display only
5. Supabase MCP wired into Cowork so Claude can read and write it

The point of V1 is finding out whether the data model survives a real week.

**Then, in order:** document intake UI → email extraction with approval queue → study engine →
Obsidian two-way → agent status → auto-scheduling.

---

## Risks worth naming now

**Over-capture only works if pruning is fast.** You chose aggressive capture and a weekly sweep;
that's the right call, but it lives or dies on the review UI. If clearing the queue takes more
than a few minutes it stops happening, the queue rots, and you stop trusting the dashboard.
Design the sweep before designing the extractor.

**Two-way Obsidian sync is the most likely thing to break this.** Bidirectional sync between a
database and hand-edited files is where systems like this usually die. Generated notes carry a
fenced editable block; everything outside it is machine-owned; last-write-wins by `updated_at`;
the sync never deletes vault content, only marks orphans.

**Syllabus parsing is inconsistent by nature.** Every professor formats differently, dates are
often relative ("week 6"), and revisions land mid-semester. Expect to correct the first parse of
each one, and build re-parse-on-update rather than assuming one shot.

**Deliverables as planning unit vs. persistent concept state** resolves only if every deliverable
is tagged with the concepts it touches. `deliverable_concepts` has to be populated at ingest,
model-assisted, or the concept model stays empty.

**Supabase free tier egress** already bit Hephaestus. Column selection and pagination from the
start.

**Notability is manual by choice** — it's only in the system when you remember.

---

## Sleep, and the Hephaestus boundary

**Shared data, separate apps.** One Supabase project holds the body-and-time layer — sleep,
training load, sessions, readiness. Hephaestus reads it for the social fitness product; the
dashboard reads it for planning. Two consumers, one producer.

The reason not to merge the apps is narrower than "they're different products": **Hephaestus is
multi-tenant and the dashboard is not.** Grades, deadlines, and screen time have no business
inside an app that ships to strangers and is currently in App Store review. Keeping the
surfaces apart also keeps the release cadences apart — the dashboard can change daily.

Concretely: the Brain of Hephaestus layer already publishes a rolling training-state doc from
deterministic facts. **The dashboard consumes that document rather than recomputing load and
readiness.** Nothing about training gets built twice.

### Sleep capture — manual, which means capture must cost nothing

Sleep is entered by hand, so the design problem isn't accuracy, it's abandonment. Manual data
that requires typing dies in week two. The pattern that survives:

- The system **guesses** from your established pattern and from first/last phone interaction
- The morning brief shows that guess as a single line you confirm or nudge
- One tap is the entire interaction; skipping just carries the guess forward, flagged as low
  confidence

Store `confidence` on every sleep row so the planner can tell a confirmed night from an
inferred one, and never present an inferred figure as measured.

### Sleep is tracked, not enforced

The planner **never blocks you from scheduling**. What sleep does is inform whether a block is
realistic: a 7:30 AM study session after a 1 AM bedtime isn't a study session, it's a lie in
the calendar, and the system should say so rather than silently planning around a version of
you that doesn't exist.

One distinction worth holding, given there's no hard floor: **the planner shouldn't author
blocks it believes you can't honour, even though you remain free to put them there yourself.**
What the machine schedules and what you schedule are different things. That keeps sleep out of
the optimizer's budget without the system ever telling you no.

### The thing only you can build

You'll have recall-check scores — a *measured* retention outcome, not a self-report. That means
sleep can be correlated against how well you actually learned, rather than against how you felt.
Almost no one has both halves of that. Worth instrumenting from the start even if the analysis
comes much later: log sleep confidence and hours alongside every `recall_item` result, and the
dataset accumulates whether or not you ever look at it.

---

## Conflict detection

**Governing thesis: better safe than sorry.** The system flags anything that *might* collide,
and Josue dismisses what doesn't matter. A missed conflict costs a real-world failure; a
false positive costs one tap. Those are not symmetric, so the threshold sits low.

This is the same stance as the review queue's over-capture, applied to time instead of
information — worth noting that it's now a **system-wide principle**, not a per-feature
setting. Anywhere the system could either stay quiet or speak up, it speaks up and gives you
the mute button.

What that means concretely:

- **Flag on turnaround, not just overlap.** Two events that don't overlap can still be a
  conflict — a class ending 4:00 at Bryn Mawr and a meeting starting 4:30 at Haverford is a
  travel problem, not a calendar problem. The detector needs a location model and a rough
  transit time between known places.
- **Dismissal is a first-class action with memory.** Tapping "not important" has to persist —
  and crucially, it has to persist *at the right scope*. Dismissing "Monday seminar → Monday
  practice" once should silence it for the whole recurring pattern, not resurface it every
  Monday for fourteen weeks. Nothing kills a warning system faster than one that won't take
  no for an answer.
- **Dismissals are per-pattern, revocable, and visible.** A "dismissed conflicts" list you can
  reopen, so muting something in week two doesn't mean forgetting it existed by week nine when
  the season starts and the calculus changes.
- **Severity, not binary.** A five-minute walk across one campus and a thirty-minute
  cross-campus drive are both flagged, but they shouldn't shout equally loudly.

Schema: `conflicts` (event_a, event_b, kind, severity, detected_at) and `conflict_dismissals`
(pattern_key, scope, dismissed_at, note). The pattern key is what makes recurring dismissal
work — hash the pair of recurring series, not the pair of instances.

---

## Parked — decided to build eventually, not now

**Full syllabus set.** Nothing seeds until these exist. Blocking V1's real test, not V1's schema.

**Social accountability layer.** Friends see your screen time beside the assignments you had
that day; you see theirs. When the ratio is egregious, they get notified you were scrolling
instead of working and can nudge — the nudge is a joke, the visibility is the mechanism.

Three notes on this one, recorded now so the parked version is honest:

- **This is Hephaestus's thesis pointed at coursework.** Standing appointment, co-presence as
  proof, the crew as redundancy — same structure, different domain. Worth deciding later
  whether it's a feature here or a second surface on infrastructure you've already built.
- **iOS will not hand you raw screen time.** The Screen Time APIs (FamilyControls /
  DeviceActivity) are built so usage data stays on-device and private to the user; the
  entitlement is gated on Apple's approval and aimed at parental controls. Reading a number
  and shipping it to your friends is not a thing the platform allows.
- **What it *does* allow is the interesting version anyway.** You can register thresholds and
  receive an event when one is crossed. So friends never see "4h 12m on TikTok" — they see
  "Josue blew past his limit on a day with three things due." Less data, same social pressure,
  and arguably a better product: it's a signal, not surveillance.

---

## Open questions

- ~~Which Supabase project~~ — **resolved: second-brain (`vafufoksbubesiygmyri`)**, restored from paused. Hephaestus prod (`thgyopjeujkaskoxdeac`) holds 50 real users and is off-limits for personal academic data.
- `cal_events` is live and seeded with the real Fall 2026 schedule (28 rows). RLS is on but the policy is open to `anon` — fine for a personal file, must be replaced with real auth before anything else touches it.
- Does Google Calendar stay a write target, or does the app own scheduling outright?
- Where does the extraction job run — Supabase edge function, Mac launchd, or a scheduled Cowork task?
- Granola export path — API or manual?
- Personal Gmail needs connecting as a second account; right now the connector only reaches Haverford
- Fall course list and syllabi. Nothing can be seeded without them
