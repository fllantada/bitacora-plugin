---
name: bitacora
description: "Work with the project logbook (bitácora) as a collaborator — read the project's context, write dated entries, record decisions —made, or open as a consultation for whoever decides them—, and keep the shared record of what happened and why. Use when the user mentions the bitácora / logbook, wants to record something that happened, log a finding or a decision, check what was decided, read the project context, or asks what the logbook says about a topic."
---

# /bitacora — the project logbook, as a collaborator

The **bitácora** is the project's shared workspace: the place where complex topics get
analyzed, decisions get recorded one by one — each with its frame, made with its verdict or open for whoever decides it — and the day-to-day record of what happened
— and why — accumulates. It lives as a web app the owner runs; you talk to it over HTTP
with the `bitacora-api` client, and you read it in the browser with your email login.

**You are a collaborator.** Everything you write is stamped with your name by the
server, and the web shows every record's author — yours in one color, everyone else's
in another. Write freely: attribution is the mechanism of trust here, and visible
authorship replaces asking for permission.

**Step zero, every time this skill is invoked: `bitacora-api version "${CLAUDE_SKILL_DIR}"`.**
The plugin updates itself, and the session works with the instructions it loaded when the
skill was invoked: a new version can land in between without anything saying so. With the
skill's folder, the command compares three versions —the one this session loaded, the
installed one and the latest published one (the server knows it: the same push deploys
both)— and says what to do about each difference. If the loaded one is older than the
installed one, tell the user in one line what it prints —a new session, or `/reload-plugins`
and invoking the skill again, because the reload keeps the text already read in the
context— and carry on. If there is a newer published one, run the update it prints, tell
the user, and carry on — whatever the API answers is the truth in force, and its 400 errors
name the right door whenever something moved. And if the check can't reach the server
— no network, or your key expired — it stops nothing either: carry on with the work,
writes queue themselves, and an expired key is renewed with `bitacora-api renovar`.

**When the logbook's model changes, the project's material still carries the previous
shape until its owner adapts it.** Adapting means reclassifying the project's own material,
and that belongs to whoever owns it, so the one-time notice goes to the owner's sessions.
`bitacora-api adaptacion` lists the pending ones on request, with what changed and which
gesture adapts each.

## Setup — once per machine

Your invitation email carries a one-time claim code. Exchange it for your personal API
key (the key itself never travels by email):

```bash
bitacora-api alta <code>
```

That stores `<project>=<key>` in `~/.config/bitacora/config.local` (permissions 600,
never in git). The email also has your sign-in link for the web app.

## Key renewal — self-service, two commands

Your key expires on its own every few months. You never have to track the date:

- **Before it expires**, an email arrives automatically ("Your … logbook key needs
  renewal") with a fresh claim code — just run the `bitacora-api alta <code>` line it
  contains, and the key rotates in place. Done.
- **If it already expired**, the API tells you exactly that, and the fix is:

```bash
bitacora-api renovar        # sends a fresh code to your registered email
bitacora-api alta <code>    # exchange it — the renewed key is stored for you
```

`renovar` works with the expired key as proof (it goes through its own door), and the
code only ever lands in your inbox — holding the key alone is never enough to steal a
renewal. Nothing else changes: same access, same name, fresh key.

## What the owner is working on — the project's MCP, from Claude Code

When you want to know what the project owner is working on and what is planned next —
before picking something up, or to see whether anyone is already in an area — register the
project's MCP. The owner sends a command with your key inside; run it once in the terminal:

```bash
claude mcp add --scope user --transport http bitacora-<project> https://bitacora.dev-fran.com/api/mcp --header "Authorization: Bearer <key>"
```

With this plugin installed, `bitacora-api mcp` registers the same server with your key
(«bitacora-<project>» in Claude Code). `/mcp` inside Claude Code turns it on and off, and
`claude mcp remove bitacora-<project>` removes it. The MCP opens the projects where the owner
turned it on.

From then on, in any Claude Code session, your agent has the read-only tool
`objetivos_abiertos`: the open goals of the project, each with its progress, its three
sections (what it is after, why, when it is achieved), the plans, bugs and manual steps
pursuing it —their progress, area, pull request and backing source— and the sources
registered for its areas. Pass `area` (an area slug) to keep only the goals that touch it.
Every text comes in its original language with its `idioma` next to it, and the agent
translates it into yours. `bitacora-api alta` re-registers the MCP when it rotates your key.

## When invoked bare — open the board, then talk with the project

`/bitacora` with nothing else is an invitation to **talk with the project**. Do this,
in order:

1. **Resolve the project** (cwd, or `-p`; if nothing resolves, list the projects in
   `~/.config/bitacora/config.local` and ask which one).
2. **Open the board in their browser**: run `$API abrir` — it fetches a fresh one-time
   sign-in link and opens the project's board, no login friction. The person now SEES
   the board while you talk.
3. **Read the project yourself, quietly**: `$API contexto` (the glossary, stack and
   flows — skip if you already read it this session) and `$API tablero`.
4. **Present a two-line pulse and ask.** Name what's actually alive — the areas at the
   front, the pending plans (that is where work resumes), the freshest thing that happened
   — and ask what they'd like to do: resume a plan, write an analysis, log something that
   happened, record a decision that was made, or just read. For example: *"The board is
   open in your browser. Two areas are moving — search and pricing — with three pending
   plans between them. What would you like to dig into?"*
   Always offer from the REAL board, never a generic menu.

From there, conversation: answer questions from the logbook's content (search, areas,
documents, decisions), record what they tell you as entries, record decision points when
a real trade-off gets settled. You are the project's memory speaking.

## The rest of the routing

| The user says | What you do |
|---|---|
| `/bitacora <area>` · `/bitacora area <name>` | Read that area: `$API area <slug>` (its definition and its place) and `$API subarea <place>` (its pending plans, latest entries, decisions and documents). The argument may be an alias — `marketing` reaches Commercial, `posicionamiento` SEO. |
| `/bitacora <area> <something that happened>` | Write the dated entry (see *Writing entries* below). |
| `/bitacora <area> decision <what was decided>` | Record the point — ALREADY made — in the area's decision book, with its full frame and its verdict, or the server rejects it. What still waits on someone is a consultation (see *The Consultation*). |
| `/bitacora <area> we need to <something to do>` | Open the plan: how it gets solved and where it closes. |
| `/bitacora plan <topic>` | Build the plan out of what was just discussed: ask FIRST which area it joins, require where it closes, and write it into the area (see *Planning* below). |
| `/bitacora what is left to do` | The project's execution front. |
| `/bitacora sources` · `/bitacora what do we have on <topic>` | The source register: what the client handed over, how old each thing is and which one rules (see *The sources* below). |
| `/bitacora refresh the sources` · `/bitacora are the sources up to date?` | Fetches the live ones by their origin, compares the fingerprint and stamps the mirror (`refrescar`); the one it could not reach it names, with what to ask for (see *The sources*). |
| `/bitacora record this source <what arrived>` | Register it: its kind, where it is read from, who produced it, its date and its tags. |
| `/bitacora I just pulled <the source>` | Record the copy and move its date (`sincronizada`). |
| Something that matches nothing | It's probably a topic whose area you have not spotted — list the areas and ask, rather than failing. A good idea that waits for its moment goes to the area of its topic with the priority `algun-dia` («someday»). |

Nothing runs on its own: the logbook is written when invoked, never by a hook — a
record that writes itself stops being judgment and becomes a log.

## The client

```bash
API=~/.local/bin/bitacora-api

$API -p <project> contexto      # FIRST READ on arrival: language + stack + flows + the cycle instructions, in one call
$API -p <project> instrucciones # how the job cycle runs HERE, as raw markdown (404 until the owner loads them)
$API -p <project> tablero       # the board: every area with its pieces, and the goals apart
$API -p <project> areas         # the project's areas
$API -p <project> area <slug>   # ONE area: its name, its place, its `estado` —its definition: what that world is today—, its `vigentes` (the lasting analyses: id, titulo, enlace), its `objetivos`, the open goals that cross it, each with its `avance`, and its `flujos`, the ones living there first: `vive`, the `casa` of one passing through, its `madurez` and the `enlace` that opens it seen from the area
$API -p <project> subarea <place> # the area's place: its pieces, entries, decisions and documents
$API -p <project> estado <slug> # the area's definition in full: the current snapshot with its sections, its milestone and its chain of earlier ones
$API -p <project> libro <slug>  # the area's book: what was decided and done there, newest first · `libro objetivo <id>`, a goal's
$API -p <project> buscar "x"    # search across everything you can see
$API -p <project> documento linea <place> <doc>   # a document's raw markdown
```

The project resolves from your working directory when it sits under a workspace root —
`~/ProyectosDev-Local`, plus any `raiz=<path>` line in `~/.config/bitacora/config.local`,
which is how you add wherever your own projects live. A folder named differently from its
project is translated with an alias — `$API alias <folder> <project>` adds it, and
`$API alias` lists the roots, the aliases and the projects with a key without showing any
key; a numbered copy (`acme-2`, `acme3`) resolves to `acme` by itself. Outside every
root, `-p <slug>` sets it explicitly and always works. `$API proyecto` says which one
resolved.

Writes take a JSON body on stdin:

```bash
$API -p <project> entrada <area> <<'JSON'
{"tipo":"hallazgo","titulo":"…","cuerpo":"…"}
JSON

# A decision goes in whole or not at all — the server rejects one without its frame. With
# its verdict it is born made; without it, it is born open —a consultation— and names who
# decides it (`decide`, see *The Consultation*). One that settles a clash between sources
# names them, `"fuentes":["<slug>"]` from the register (400 `fuenteInexistente`), with
# `"punto":"the spot in dispute, in one line"`: each source then serves it.
$API -p <project> decision <area> <<'JSON'
{"titulo":"…","veredicto":"what was decided",
 "bloquea":"what was blocked while this stayed undecided",
 "opciones":[{"titulo":"…","implica":"what choosing it costs"},
             {"titulo":"…","implica":"what choosing it costs"}],
 "recomiendo":0,"recomendacion":"why that one and not the others",
 "cierraEn":"…","cuerpo":"…"}
JSON

$API -p <project> corregir <id> <<< '{"veredicto":"…"}'                 # a decision, through its own door
$API -p <project> corregir analisis <id> <<< '{"cuerpo":{"en":"…"},"diagramas":[…]}'   # any other piece
$API -p <project> mover analisis <id> <<< '{"estado":"descartado","nota":"why it stopped holding"}'
```

## An area holds TWELVE TYPES, each with its own door

An **area** is a world of the project — search, the engine's infrastructure, the contract —
and the PLACE where its work lives: what hangs from it has a type. A topic of a few weeks is
a piece of the area it belongs to. The type is what sets its door, its desks and its
colour:

| Type | What it is | What opening it costs | Desks |
|---|---|---|---|
| **Analysis** | what was understood about a topic; a **lasting** one (`"vigente":true`) explains something that endures and stays in view while it holds | its body | escrito, or descartado when it stopped holding: it is material you read |
| **Plan** | how something gets solved — strategy AND execution; it also carries a dispatched job | its body and where it closes | pendiente · encargado · en-curso · entregado · hecho · descartado |
| **Bug** | a defect found while doing something else | its body, with What happens · Where · How to reproduce | abierto · arreglado · descartado |
| **Manual step** (`gestion`) | the type retired on 2026-11-05: what a person does by hand is now written as the plan's blocker (§Manual steps). The ones that exist are read, moved and corrected | the door answers 400 `tipoRetirado` | por-hacer · pedida · hecha · descartada — closing it takes its `nota` |
| **Client-Report** | what goes to the client, from the draft on | its body | preparacion · aprobado · entregado |
| **Decision** | a trade-off with its analysis: made, or open and waiting on whoever decides it | the whole frame, and its verdict or who decides it (`decide`) | abierta · decidida · aplicada · descartada — `resuelta`, the inherited one, reads as aplicada |
| **Simulation** | the experiment before adopting a change: the session runs the arms, a person grades | its body, the hypothesis, the success criterion, two arms, the sample and the rubric | disenada · aprobada · corriendo · calificando · concluida · descartada |
| **Consultation** · **Client Question** | something that holds something up: the OPEN decision, with who decides it —the person, the client or the session—; several gather in a BATCH the person answers in one go ON THE WEB, and the batch that is a client question gathers what the client decides (§The Consultation) | the batch, its title and its `queEs` —what it holds up and what happens with what is decided—; each decision, its whole frame and its `decide` | the batch's, read from its decisions: abierta · contestada · aplicada · descartada; the client's, por-preguntar · preguntada · respondida · aplicada · descartada |
| **Visual Check** | what gets approved by LOOKING: the run of screens a session produced; the person accepts or rejects each screen ON THE WEB, with the before and the after in the same place | its `queEs` —one line for the owner—, the run it verifies, and its steps: each with its context, the capture under judgement, how you get there and its step of the run; the highlighted screen carries the session's doubt and the change it would make | abierto · contestado · aplicado · descartado |
| **Verification** | what gets looked at AFTER delivery, from a date —a campaign read seven days after launch, a weekly retro, an account's first month—: no goal counts it, so none waits for it (§Verifications) | its body, with What we look at · How we look, and its `desde` (YYYY-MM-DD) | pendiente · hecha · descartada — closing it takes its `nota`: what was seen |
| **Request** (`solicitud`) | what one of the owner's bots asks to have built to do its job —a missing piece of data, an earlier alert, a change in what it watches—: it lives in the area of its topic and says at every moment what happened to the ask (§Requests) | its body, with What's asked · Why | abierta · tomada · hecha · descartada — taking it and marking it `hecha` name its `tomadaPor`, the plan or goal that handles it; reopening it drops it, and closing it takes its `nota` |
| **Goal** | what several pieces pursue TOGETHER —the back end, the web and the app of one feature—: it belongs to the project and is born with no place; each plan, bug or analysis names it in its `objetivo` field, and its page lists what pursues it with the progress (§The Goal) | its body with three sections, no code and within the ceiling of «What changes»: What we're after, Why and When it's achieved | abierto · logrado · descartado — closing it takes its `nota`, and `logrado` takes no active plans: its pending plans are dropped with it |

```bash
$API -p <project> analisis <area> <<'JSON'
{"titulo":"…","queEs":"what the reader will find","cuerpo":{"en":"# …"}}
JSON
$API -p <project> plan <area> <<'JSON'
{"titulo":"…","queEs":"…","cierraEn":"the PR that brings it","prioridad":"alta","visual":"ninguna","modelo":"opus","esfuerzo":"high","cuerpo":{"en":"<the nine sections of the handoff: # What changes · # Source · # Task · # The idea · # Destination · # Context · # Pattern to follow · # Scope · # Out of scope>"}}
JSON
$API -p <project> bug <area> <<'JSON'
{"titulo":"…","prioridad":"critico","cuerpo":{"en":"# What happens\n…\n\n# Where\n…\n\n# How to reproduce\n1. …\n2. …"}}
JSON
$API -p <project> client-report <area> <<'JSON'
{"titulo":"…","ficha":{"For":"who receives it"},"cuerpo":{"en":"# …"}}
JSON

$API -p <project> de-la-subarea <place> planes      # a place's plans, with their bodies
$API -p <project> tipo planes                 # every plan in the project
$API -p <project> abiertos bugs               # the bugs still open, across areas: critical ones first
$API -p <project> abiertos bugs critico       # only the critical ones still open
$API -p <project> item planes <id>            # one whole: its body, its place (`hilo`) and how it moved
$API -p <project> mover planes <id> <<< '{"estado":"hecho","nota":"how it closed"}'
$API -p <project> mover planes <id> <<< '{"hilo":"the-area-it-belongs-to"}'   # move it to its area (slug or alias)
$API -p <project> mover planes <id> <<< '{"tambienEn":["mobile"]}'   # also visible from other areas: the whole list, [] for one place
```

**A PIECE CAN BE SEEN FROM MORE THAN ONE AREA.** It is one single element: it lives in the
area where it is written —its address, its number, its screenshots— and `tambienEn` names
the other areas it is also seen from. The menu, each area's page, timeline and definition show
it as their own. The test is the reader's question: does whoever opens that area need to
see this piece? A pricing plan that changes the whole app lives in Commercial and is also
seen from Mobile. Declare it in the same act you choose the area (`"tambienEn":["mobile"]`
when opening it), with the same names a route takes —slug or alias—.

**AN ANALYSIS BELONGS TO THE PROJECT AND CARRIES THE AREAS IT TOUCHES AS TAGS.** It is born
with no place —`$API -p <project> analisis` on its own, or with an area so it leads its tags,
through the place's door, which is an alias of its own— and `areas` names the areas it talks
about: it is read inside each of them —its page, the page of each of its places (`subarea`),
«What we know», its book and its timeline—, «The analyses» in the navigation lists it with its
areas in the margin, and writing it touches the clock of each one tagging it. Tag it when
writing it or later, with the whole list:

```bash
$API -p <project> analisis <<'JSON'
{"titulo":"…","queEs":"what the reader will find","cuerpo":{"en":"# …"},"areas":["infra","seo"]}
JSON
$API -p <project> analisis <area> <<'JSON'
{"titulo":"…","queEs":"what the reader will find","cuerpo":{"en":"# …"},"areas":["infra","seo"]}
JSON
$API -p <project> corregir analisis <id> <<< '{"areas":["infra","seo"]}'   # the whole list
```

Each name is the slug of a live area, or of one of its sub-areas, which leads to its area: a
retired one answers 400 `areaRetirada` and one that doesn't exist 404 `areaInexistente`. The
answer and the reading of the analysis bring `areas` as they were saved. It lives with no
place: moving it (`{"hilo":…}`) or giving it `tambienEn` answers 400 `sinLugar` — its areas
get corrected with `areas`.

**Each analysis reads at its project page, `/<project>/analisis/<id>`**: it is the address the
API answers in its `enlace` and the one that goes to the chat, a report or the client, and it
stays put when the analysis changes areas. The page shows it with its header, its diagrams, its
flows and the route of the floor of its first tag; once published, it reads outside at
`/publico/<project>/analisis/<id>` with its password. The place address it had,
`…/linea/<place>/<slug>`, leads to the new one, so the links already written keep working.

```bash
$API -p <project> item analisis <id> | jq -r .enlace   # → https://…/<project>/analisis/<id>
```

**AN AREA'S LIST SHOWS WHAT IS ALIVE, NEWEST ANALYSIS ON TOP.** What stays in view is decided
by one rule each type declares in the registry (`retira`), derived from its desk and the
clock: **the fixed bug** and **the working analysis untouched for more than
`DIAS_DE_SILENCIO` days** —the same silence that dims an area on the board— leave the live
list and go with what was discarded to **«Earlier»**; the fixed bug also leaves the menu and
the phone navigator, and the analysis stays in «The analyses» of the menu and in the phone's
Analyses axis. «Earlier» is the folded pile at the foot of the sub-area and goal pages, with
its count; from the area they are read on the page of their type (`/<project>/area/<slug>/<type>`), which lists them all. Each one still
opens at its address, search finds it, the per-type axis lists it and the API serves it as
always. **A lasting analysis stays in view however quiet it gets**, and leaves only when it
is discarded: it explains something of the world —how an engine works, the limits that were
validated— and serves whoever opens the area months from now without context. Working
material serves one moment of a goal, and leaves with its silence. The rule is derived from
the desk, the clock and that mark: **a reopened bug comes back with its desk, rewriting an
analysis brings it to the top**, with its whole body —
`$API -p <project> corregir analisis <id> <<< '{"cuerpo":{"en":"# …"}}'`—, and marking it
lasting brings it back with its date
(`$API -p <project> corregir analisis <id> <<< '{"vigente":true}'`, `false` takes it off;
marking leaves its clock still). Live analyses
**head the list**, under the open critical bug only, newest first and **with their day in
view** in every list they appear in, the menu included; what was touched today reads
**«today»**, highlighted, on the reader's own clock. A freshly written analysis opens its
area by its date, and what already happened stays on record at the foot.

**A piece is written naming its AREA.** Before writing, ask which area this is the analysis
(or plan, or bug) of, and name it: `$API plan <area>`, `analisis <area>`, `bug <area>` —
the server hangs the piece from the area's place, and creates the place when it is
missing. **When the topic is a world of its own that no area holds, open the area**
(`$API abrir-area <<< '{"nombre":"Sign-up"}'`) and say so in your report. A piece left in
the wrong area moves with `mover` and `hilo`, naming the right one: it lands after the ones
already there and keeps its address unless it clashes.

**An analysis goes up SETTLED.** Clear the open questions first, in the session where
the person who can answer them is — then write. An analysis arriving with ten questions
inside hands the work back in the one shape nobody can act on: prose with no desk, absent
from every front. Ask what changes what has to be done now; when one option covers the
other and costs the same, take the one that covers and say so. **What stayed unanswered
goes up as a PLAN**, one per item, its `cierraEn` naming what closes it — a plan shows up
on the front and gets closed, and the same question buried in an analysis shows up nowhere.

**The Plan is what has to be DONE.** It is the plan you would write to solve something,
with its execution — which is why it has a desk and gets closed. A **Bug** is a fact, not a
decision — no trade-off frame, which belongs to the decision — so a defect found outside
your scope gets written down with its analysis and you carry on without the fix.

**Its door charges the three questions that make it workable**, as headings in the body:
**What happens** (what the system does and what it should do), **Where** (the piece, route
or screen, and in which environment) and **How to reproduce** (the steps or the command
that show it again). They are charged when it is opened, because a defect is told while it
is fresh: whoever saw it is the only one who can write them, and without them whoever picks
it up months later has to rediscover the defect first. And the reproduction is what gives a
bug its own expiry: it gets run before the fix, and one that no longer shows up is closed
saying exactly that. A person can also close it from the bug's page, with **Resolve** (to `arreglado`, with a line saying what happened) and **Ignore** (to `descartado`, one click): the move lands in the history with its note, so a session coming back to the bug reads who closed it and why.

**Every bug has a `prioridad`, in the words of defects: `critico`, `mayor`, `menor` or
`algun-dia`** — critical, major, minor, the classic Jira scheme: the order it is taken in among
the bugs at its same desk, and last the «someday» bug that waits for its moment in the area of
its topic. A bug that declares none is `mayor`, and every read serves it with that value.
**An open critical bug HEADS every list that shows it**, ahead of the work order: on the
area's page, in the menu, on the by-type axis —where the critical ones open the page in their
own «Critical» batch across areas, with a «Critical» filter next to the tabs— and first in
`abiertos bugs`. It is declared when opening the bug if you know it, and corrected like the
plan's, in any desk: `corregir bugs <id> <<< '{"prioridad":"menor"}'`.

**The Simulation is the experiment before adopting a change**, and the run produces while
the grading decides: the session designs it and runs the arms over a sample, leaving what
each arm produced; a person approves the design, grades the outputs blind on the web,
picks the right one and concludes. See *Simulations* below — grading is a collaborator's
job as much as anyone's.

**The decision enters, gets corrected and moves through its own door** — `decision`,
`corregir`, `decidir` and `aplicar-decision`. It is born with its whole frame, so a generic
door that skipped it would be the shortcut a passing thought takes into the book. What
still needs deciding is a **consultation** —an open decision, with who decides it—, and the
work of getting to its frame is a plan.

If you are offline, writes queue in `~/.config/bitacora/pendientes.jsonl` and upload
on the next write. Field values like `tipo` and `estado` are in Spanish — they are the
API's vocabulary.

## Two languages: what you write travels in both

A project declares the languages its material is written in, and `$API -p <project>
contexto` tells you which. **When it declares more than one, every text you write travels
in all of them** — not only long prose: the title of an entry, the point you open, the word
you define. That text is what a reader sees before opening anything, so one language alone
leaves the workshop split: the interface in theirs, the board in someone else's.

Any text field takes its layers where it used to take a phrase:

```bash
$API -p <project> entrada <area> <<'JSON'
{"tipo":"hallazgo",
 "titulo":{"en":"Facets are counted per record","es":"Los facets se cuentan por registro"},
 "cuerpo":{"en":"# …","es":"# …"}}
JSON
```

**A bare phrase still works** and means what it always meant: that text goes into the
record's original layer. Losing a write because it came half-dressed costs more than
storing it in the language it was written in. Whatever is left without its other layer
shows up in `por-traducir` — the queue carries records as well as documents — so it can be
picked up later; writing both in the same act is what asserts they say the same thing, and
what keeps the board from reading half-and-half in the meantime.

**`escritoEn` is the record's original language**, declared once for the whole record: a
piece's title and its body are born together and in the same language. It defaults to the
project's first declared language; name it when you write in another one:

```bash
$API -p <project> entrada <area> <<'JSON'
{"escritoEn":"en","tipo":"hallazgo",
 "titulo":{"en":"Facets are counted per record","es":"Los facets se cuentan por registro"},
 "cuerpo":{"en":"# …","es":"# …"}}
JSON
```

**To READ in your language, the `-i` flag.** It applies to everything the command brings
back: the board, an area's place with its chronology, the glossary, the stack, the flows and
the search.

```bash
$API -p <project> -i en tablero     # the whole board, in English
$API -p <project> -i en contexto    # the triad, in English
```

Without the flag you get the project's own layer, and whatever lacks the language you asked
for falls back to its original — honest material in the language it was written in, never a
blank screen.

## The unit is the area

An **area** is a world of the project — search, the engine's infrastructure, the contract,
the commercial side — and the place where its work lives: it is still there once today's
work is done. Its dimensions: its **pieces** (the twelve types above), the **decision book**
(what was decided, one point at a time), the **chronology** (dated entries: what
happened, when, why in that order), its **definition** (what it is today) and its **book**
(what was decided and done there, newest first). A topic of a few weeks is a **piece** of its area.

**The area's page reads as the world it is**: its definition, and under it the area's world in
three derived sections of five rows each —«The goals that cross it», each with its progress
bar; «The flows», one row per flow that touches it, the ones living there first and then the
ones passing through with the dot of their home, each with its maturity, its open cuts and the
short strip of the screens of its stretch, opening the flow seen from the area; and «What we
know», its newest lasting analyses—, then its sources. Plans and bugs are read from the flow
they touch, from their goal and on their pages: at the foot, «The work» counts one row per
type with its live pieces and its critical bugs, linking to its page
(`/<project>/area/<slug>/<type>`), and links to the attachments, the timeline and what was
decided —the area's book—; «The latest settled» shows the five newest lines of its book. Then
what waits on a decision, what is on hold, and its access. The left menu reads like the phone navigator: the goals first, then the areas —each
one opens its page and unfolds its open bugs, the critical one on top and the «someday» ones at
the foot— and last all the analyses, in one list from the newest to the oldest with each one's
area and day in the margin, with Harness at the foot of the centre's areas; a piece's route reads Home › Area. An area with
more than one place belongs to a project whose `sin-subareas` adaptation is pending: it is
read with its sub-areas, and the owner folds each one into its area
(`fusionar <sub-area> <area>`: its pieces keep the sub-area's name and brief as their
topic) or raises it to an area of its own (`ascender <sub-area>`).

**Three areas exist in every project**, even empty, called the same in all of them, with
their name and their existence fixed (renaming or deleting one answers 400 `areaObligada`):
**Commercial** (`comercial`, alias `marketing` — a project that already had `marketing`
keeps it as its Commercial, and both names lead there), **QA** (`qa`: what is tested and how) and **Harness**
(`harness`: the tooling the project works with, one harness for every account —each
account's Harness area keeps its reports, and the centre, the owner's `bitacora` tenant, keeps
the analysis, the snapshot and the plans that improve it—). Harness is read from the centre:
the project's menu, phone navigator, home and by-type axis leave it out, and its page opens by
its address. Whoever arrives at any project knows
without asking where selling, testing and the tooling go. **SEO** (`seo`, or `posicionamiento`
in the project that already worked there) is the area of the project that works on how it
gets found on Google, on Bing and in the AI assistants that answer by citing: it is called
«SEO» and carries its sixth section wherever it exists. **What waits for its
moment lives in the area of its topic with the priority `algun-dia`** («someday», the last
word of the plan and of the bug): it hangs at the foot of its list and the area's count leaves
it out. Nice To Have was retired: its place is read while it holds something open, and writing
there answers where the new goes. A review leaves its results in two accumulators: what a
review finds travels as a finding with its fate, and what can wait lands in nit —read in «To
group» on the page of the area of the plan whose review left it— while what the process
learnt —each FIX, what did not hold— lands in Harness, «What reached the review». **The review of the session that builds is
a FIX loop; everything else piles up in harness and in nit, and gets processed when someone
opens the owner's /harness or /nit** —nit in the account, harness in the centre, which reads
every account. A review of another author's PR asks that author for
what breaks —each FIX with its Blocking row (a bug, a broken contract, security, data
integrity) and its ASKs, `al-autor`—; its style FIX is born `para-harness`, lands in Harness
and nowhere else, and harness turns it into a lint.

**And every area carries its definition**: a snapshot of what that world is today —who uses
it and what it does—, read in full on top of the area's page —its date, its milestone, its
`# What it is`, what happened since and its sections, with «← Previous» to the earlier one—
and with its history at `/<project>/area/<slug>/estado`; the address and the commands keep
the earlier name, `estado`. What is in motion is told by the goals that cross the area, on
the same page. It is a series of
snapshots and the latest one is read; each carries the milestone that produced it —an
achieved goal that changed that world, a client source that redefined it—, the `plan` whose
sign-off was that milestone and the achieved `objetivo` (goal) that prompted it, each by its id
when there was one and both together when the plan's sign-off achieved the goal (an id that is
not a goal of the project answers 400 `objetivoDesconocido`), and the earlier
ones are the history, walked one step back at a time with "Previous". **The body tells the
area's world**, from the broadest to the most specific, and the server requires its sections
in this order: `# What it is` (what that world is, who uses it and what it does today, in two
to four sentences, without code), the
sixth section when the area carries one (below), and `# The map` (a `d2` drawing of the
pieces with their state, with its legend underneath; a box that names one of the area's flows
carries `link:` to it seen from the area, `https://bitacora.dev-fran.com/<tenant>/flujo/<slug>?area=<area>`,
and on the page it opens the flow's card on hover —its name, what it is about, its maturity and
its first screens— and the flow on click). **A snapshot that brings `# What
changed` pays it after the map**: what changed in the area since the previous snapshot, told
by the session that takes it in the words of whoever uses the system and without code —
empty or «None» answers 400 `estadoIncompleto`—, and underneath it the page lists by itself
what was signed, decided and achieved in the area between the two snapshots. Once the project
closes its `estado-actual` adaptation, every snapshot with a previous one pays it, except
Harness's, until the project closes `definicion`: from then on only the snapshot that brings
it pays it. **A snapshot written with `# Where we stand` is the earlier one**: while the
project's `definicion` adaptation is pending, a snapshot that brings it and no `# What it is`
pays that entry, with the same cap; once the project closes `definicion`, every snapshot
opens with `# What it is`, and one that brings `# Where we stand` —alone or next to
`# What it is`— answers 400 `entradaDeAntes`, naming the new section. **The path of each piece of work lives
in its goal** (§The Goal): the order of its plans in the goal's own `# The map`, and what is in
flight and what waits on others, derived on its page. **Snapshots written in the earlier
shape** carry `# In flight`, `# What's next` and `# Waiting on others` after the world, and
are read, corrected and painted with it; while the project's `caminos` adaptation is
pending, a snapshot that brings any of those headings is charged with that shape —with open
plans or manual steps in the area, `# What's next` is their order, as in a goal, and
`desde.planes` lists the ones it does not name yet, each with its `tipo`—. Once the project closes `caminos`, a snapshot that brings
any of the three answers 400 `caminoEnElArea`, naming each one.
**A snapshot is read whole every time it is written**, because a person reads it end to
end: each section fits its cap in visible characters —`# What it is` 500, `# The map`
400 (its legend; the drawing does not count), the sixth section and `# What changed` 1200 each, and in the earlier
shape `# In flight`, `# What's next` and `# Waiting on others` 600 each, `# What's next`
with open plans or manual steps 300 without its checklist items— and the whole snapshot fits the sum of its
sections' caps, text outside the sections included. A table counts as text; a drawing does not. Over a cap
the server answers 400 `seccionLarga` or `estadoLargo`, listing every section with what it
carries and what fits. It slims down by drawing what can be drawn, a checklist instead of
each table, dropping what closed or repeats, and moving what explains and lasts to a
lasting analysis of the area (`"vigente":true`), linked from the snapshot in one line. **A new snapshot starts
from the area's live sources**: a live source tagged with the area whose copy is stale
answers 400 `fuentesSinRefrescar`, naming how to refresh it (`$API refrescar`, or its
skill and `sincronizada`); one that cannot be refreshed today —the Figma quota, missing
access— is declared in the body with its reason in one line,
`"sinRefrescar":[{"fuente":"<slug>","porque":"<why>"}]`, and stays on the snapshot
(declaring one that is up to date answers 400 `sinRefrescarDeMas`).
**QA's snapshot carries a sixth, fixed section right after `# What it is`:
`# How we test`** — what is tested, where each test lives, how it runs and what each layer
isolates, with its `d2` drawing —, required once the project closes its `areas`
adaptation; read it before testing a change. Harness carries its own sixth in the same
spot, `# How we work`, and SEO carries `# How we get found` —each surface where the project
has to show up (Google, Bing and the AI assistants that answer by citing), what each reads
from the site, what it understands of the project and how showing up is measured, with its
`d2` drawing—, in the project that has its SEO area and required once it closes its `seo`
adaptation. Read it with `$API estado <slug>`; a new snapshot is written when an achieved
goal changed that world or one of its sources changed (`$API escribir-estado <slug>`).
**Each area's milestone is the achieved goal that changed it**: once a goal is achieved,
`areasPorRenovar` names the areas waiting for their definition (§The Goal), and the session
that achieved it rewrites each one with `"objetivo":"<id>"` as its milestone —and its
`# What changed` while the project has not closed `definicion`—. So an area's series of
snapshots is the series of goals that changed it, and the session tells the person in one
line.

**The definition says what a world is today; its book, what was decided and done to get
there.** Every area and every goal has one, on its page next to the definition
—`/<project>/area/<slug>/libro` and `/<project>/objetivo/<id>/libro`—, and it builds itself
from what settled and what was noted, month by month and newest first:

| Piece | Enters when | Its line says |
|---|---|---|
| Decision | it was decided —`decidida`, `aplicada`, or an inherited `resuelta`— | its title and its verdict; leads to its point |
| Plan | it was signed off (`hecho`) | its title and its summary |
| Bug | it was fixed | its title and the note it was closed with |
| Analysis | it was written | its title and its summary |
| Simulation | it concluded | its title and its summary |
| Client report | it was delivered | its title |
| Entry | it was noted | its type, its title and its text |

Each line carries the date it settled: the one of the history move that took it in there
—for a decision, when it was decided, even if it was applied later—, and the writing date
for an analysis and an entry. What is open reads in the goals that cross the area and
the menu, what was dropped in its list, and a superseded entry leaves the book. **The area's
book** gathers what settled among the pieces seen from its places, its decisions and the
entries written there; **a goal's book**, what settled among the pieces that name it —from
any area—, the decisions that name it and the entries that name it: **an entry takes `objetivo`** like any piece (§The
Goal). Whoever reads its page reads it, and a guest sees the lines seen from their places.
The menu's **Book** tag on the area's row, next to **About**, leads there; so do the link in
the area's summary and, on a goal's page, the one at its foot.

```bash
$API -p <project> libro <area>           # the area's book
$API -p <project> libro objetivo <id>    # a goal's
```

Each line comes with its `fecha`, its `clase` —`pieza` or `entrada`—, its `tipo` (the
piece's, or the entry's), its title, what its line reads underneath —`bajada` on a piece,
`texto` on an entry—, its `hilo`, its `area` and its `enlace`.

The API calls an area's place a `linea` — the collection and the `lineaSlug` field keep the
name they were born with — and the place usually carries the area's slug; `area <slug>`
names it, and a piece's read returns it as `hilo`. The commands that name a place
(`subarea`, `de-la-subarea`, `documento linea`, `superar`, `capturar`) take it that way;
`hilo` and `linea` are accepted as the same word as `subarea`.

## Writing entries — the craft

- `tipo` and `titulo` are required; the `cuerpo` is markdown, quick and raw. Useful
  sections: *Qué pasó* (what happened) · *Por qué se decidió así* (why this way) ·
  *Lo que se descartó* (what was discarded — the most valuable one).
- Common types: `hallazgo` (finding), `decisión`, `bloqueo` (blocker), `entrega`
  (delivery), `reunión` (meeting), `descarte` (discarded path), `incidente`.
- **Titles name the topic in everyday words, stand alone, and fit in 60 characters.** A
  title is read in the menu, the lists, search and the timeline by someone who arrives
  without the conversation that produced it. It names the thing and what happens to it,
  with the name the thing has on screen, as someone who wasn't in the conversation would
  ask for it: the house's own words go in the body, and the title uses the reader's word.
  The conclusion and the reasoning go in `queEs` — the subtitle the lists show under the
  title — and in `cuerpo`. The test: read alone in the menu by someone arriving today, do
  they know what it's about and whether it's what they're after? "Notes from Tuesday"
  fails by being empty, and a conclusion in jargon fails by being obscure; one leaning on
  another piece ("Case B: …") sends whoever opens it looking for case A. The API measures
  it when it's written — on creation, and on a patch that brings a title different from
  the stored one, layer by layer: **60 characters** for the title of a piece, a decision
  point, an action and the day's entry, answering 400 `tituloLargo` with the rule inside.
  A stored title that comes back unchanged passes as it is.
- **The writing test:** *can this be reconstructed from the diff, the issue tracker or
  an existing analysis?* If yes, don't write it. The logbook keeps what has no other
  owner: the discovery, the why, what blocked you, what was discarded and under what
  condition it comes back.
- **Dates are real.** An entry reconstructing a past event carries its real `fecha`
  (`"fecha":"YYYY-MM-DD"`); measurements typed from memory don't go in prose — name
  the fact in words instead.

## Decisions — made or open, and each one stands alone

**A decision is a trade-off recorded with its whole analysis**: already made, or open and
waiting on whoever decides it. The open one is **the consultation**: something that holds
something up (§The Consultation). It is read on its own and understood on its own, without
opening any other document — which is why it has its own page (`/<project>/punto/<id>`) and
why the server **demands its frame** when you record it, with its verdict or with who
decides it:

| Field | What it carries |
|---|---|
| `veredicto` | **What was decided**, in one sentence — what the record answers without opening the point. With it the decision is born made |
| `decide` | Without a verdict, who decides it: `fran` (the person), `cliente` (with its `pregunta` and `urgencia`, §The Consultation) or `sesion` (the session) |
| `bloquea` | What is held up while this stays undecided |
| `opciones[]` | Two at minimum, each with `titulo` and a **developed** `implica` — the server asks for real substance, because an option without its consequences is just a title |
| `recomiendo` | The position of the recommended option (`0` is the first) |
| `recomendacion` | Why that one and not the others, **with the full reasoning** |
| `cierraEn` | Where it closes: a PR, an entry in the client record, or nothing |
| `cuerpo` | What triggered the point and where the work is. **The longest of them all** — it is the analysis, and the server measures it |

Optional: `"tanda":"<id>"` adds it to a batch, `"objetivo"` names the goal it pursues (a
published goal opens the piece outside, see *The Goal*),
`"flujos"` the runs it unblocks, and `"capturas"` the paths `capturar` returned when it is
decided by looking.

**The long fields carry a minimum length and the server says so when it rejects them.**
Don't write them with ellipses or leave them for later: a point is what someone reads two
months from now with none of today's context in their head.

A point without its frame gets a 400 naming what is missing, and an open one without
`decide` too (`sinQuienDecide`). That friction is the mechanism: the book used to fill with
points that were a passing thought with a number, because opening cost three sentences.

A point enters the book only when the trade-off was real: two live options and choosing
mattered. What a doc, a standard or the repo's law settles leaves no point — look it up
and write the answer. **And something still to DO is a plan, not a point** — that detour
is what filled the book. Work them **individually**: origin, position, verdict, one at a
time.

**Its cycle: open, decided, applied.**

| Desk | What it is | Who moves it |
|---|---|---|
| `abierta` | waiting on whoever decides it; the server serves whose hand it is in (§The Consultation) | born here without a verdict |
| `decidida` | carries its verdict and waits for the session that applies it | the answer that decides it, on the web; or the session, with `decidir` |
| `aplicada` | the session did what was decided, and its note says so | the session, with `aplicar-decision`; one recorded with its verdict is born here |
| `descartada` | the open one that stopped applying, with its note | the session, with `corregir` and its `estado` |

`resuelta` is the desk inherited from the earlier model and reads as `aplicada`. **The book
reads what was decided** —`decidida`, `aplicada` and `resuelta`—; the open one reads on its
page and in its batch.

```bash
$API -p <project> decidir <id> "<verdict>"                 # open → decidida: the one the session decides, or one that reached its verdict
$API -p <project> aplicar-decision <id> "<what was done>"  # decidida → aplicada
$API -p <project> corregir <id> <<< '{"estado":"descartada","nota":"why it stopped applying"}'   # open → descartada
$API -p <project> corregir <id> <<< '{"veredicto":"…"}'    # fixes what was decided, on a decided or applied one
```

`corregir` also fixes the frame or the text of a recorded point, and the frame never
degrades: once complete, the door demands it whole whenever one of its pieces is touched.
`cerrar` is the way out for INHERITED points left open or deferred under the earlier model —
it closes one stating its verdict (`$API -p <project> cerrar <id> <<< '{"veredicto":"…"}'`) —
and `diferir` answers with the current gesture.

A point is written short and self-contained, so someone reading it in two months
understands what was decided and why without any of today's context. References (PR
numbers, links) go in `cierraEn`. The verdict is dated in the point's history with your
name — that history is the project's "how we decided" view.

## Plans — what is left to do

The decision book answers *what was decided*; the plans answer *what is left to do* —
**the front of an area is its pending plans**. A choice still open is a consultation
(§The Consultation); the work of getting to its frame is a plan.

**What its door asks for is the body and the named close** — without the close nobody can
say whether it is done. States: `pendiente` and `hecho` at the two ends, `encargado`,
`en-curso` and `entregado` for a dispatched job in between (next paragraph), and
`descartado` for what stopped applying — marking that one `hecho` would lie about work
nobody did.

**Every plan has a `prioridad`: `alta`, `media`, `baja` or `algun-dia`** — the order it is
taken in among the plans waiting at its same desk; `algun-dia` is the «someday» plan that waits
for its moment in the area of its topic, out of the area's count. It is declared when opening the plan if you know it, and
a plan that declares none is `media`: every read serves it, with that value. Within each step
of the work order, `alta` goes first and `baja` last, and the clock decides inside each one
—on the page of each of the area's types, in the menu, in the home tray and on the by-type axis—; it orders what
is still open, and closed plans go back to the clock. Rows show it in words («↑ high
priority», «medium priority», «↓ low priority», «↓ someday»), the menu carries the arrow of
the high one and of the last two, and the plan's header shows it next to its desk. It is corrected in any desk
without moving the plan, and its history and contract stay as they were:

```bash
$API -p <project> corregir planes <id> <<< '{"prioridad":"alta"}'
```

Each type that carries a priority says it in its own words —the plan and the goal `alta` ·
`media` · `baja` · `algun-dia`, the bug `critico` · `mayor` · `menor` · `algun-dia`— and the
vocabularies are read on the same scale: the first word of each vocabulary weighs the same, and «someday» weighs the
same in both. A word from the other vocabulary gets a 400 naming
the valid ones for that type.

**Every plan says what it is built with: `modelo` and `esfuerzo`** — the model and the effort
of the session that builds it, chosen by whoever writes the plan, who knows the weight of the
work best. `modelo` is a CLI alias —`opus` · `sonnet` · `fable` · `haiku`— and `esfuerzo` one
of its levels —`low` · `medium` · `high` · `xhigh` · `max`—: `medium` for a simple,
well-specified plan of few files that leaves stored data and contracts alone, `high` for the
middle one, `xhigh` for the critical one —stored data, a contract, security, a long series—.
The door demands both when the plan is opened, at any desk: a plan without one of them gets a
400 `construccionIncompleta` naming what is missing with its values —one born `encargado` hears it
in its `encargoIncompleto`, together with everything else it lacks—, and a word outside the
vocabulary gets a 400 naming the valid ones. A plan written before them pays them when it moves
to `encargado`, in the same 400 `encargoIncompleto` as the contract. Every read serves them,
the plan's header shows them next to its priority, and they are corrected in any desk without
moving the plan, like the priority:

```bash
$API -p <project> corregir planes <id> <<< '{"modelo":"sonnet","esfuerzo":"medium"}'
```

**`bloqueadoPor` names the analysis that explains what holds a plan back** (the owner,
2026-11-05: «if something blocks it, there is always an analysis that explains that blocker or
its context»). **The situation that triggers it**: the plan cannot move because of something
outside it —a person who has to do something by hand, a release, a client's decision, another
team—. **The gesture**: write the analysis first (`/analisis`, or `$API -p <project> analisis
<area>`) and then name it in the plan, when opening it with `"bloqueadoPor":"<analysis id>"` in
its JSON, or later with `corregir planes <id>`; `{"bloqueadoPor":null}` removes it. An id that
is not an analysis of the project gets 404 `analisisInexistente`, and a type that is not a plan
rejects the field in its schema. The read `item planes <id>` serves it as
`bloqueadoPor: {"id","titulo","enlace"}`. **How it looks**: on the goal's map the blocked plan's
box is painted in a soft red with the label «Bloqueado» on its corner, which leads to the
analysis; in the goal's line by stages its row goes soft red with «Blocked by <analysis title>»
linked; and the plan's page opens with a soft red strip that links the analysis.

```bash
$API -p <project> analisis algolia <<'JSON'     # first, the analysis that explains the blocker
{"titulo":"Merch has to load the region synonyms","queEs":"what search by region waits on, and from whom","cuerpo":{"en":"# …"}}
JSON
$API -p <project> corregir planes <id> <<< '{"bloqueadoPor":"<analysis id>"}'   # then the plan names it
$API -p <project> corregir planes <id> <<< '{"bloqueadoPor":null}'               # and removes it
$API -p <project> item planes <id> | jq '.bloqueadoPor'                          # {"id","titulo","enlace"}
```

**`dependeDe` names the manual steps that already exist and a plan waits on before it starts**: the ids of manual
steps of the project, when opening it or with `corregir planes <id>`, the whole list in its
order, and `[]` removes it; an id that is not a manual step of the project gets 404
`dependenciaInexistente`. The plan's read serves them resolved in `dependeDe`, each
`{id, titulo, estado, enlace, responsable}`, and a manual step's read serves in `destraba` the
plans waiting on it. While one is still open, the plan's box on the goal's map says so
(§The Goal), and moving the plan to `encargado` answers its `aviso` naming each open step and
who does it, and leaves it assigned. A done step frees the plan, and so does a dropped one; the
order between plans lives in the map's arrows.

```bash
$API -p <project> corregir planes <id> <<< '{"dependeDe":["<manual step id>"]}'   # the whole list, in its order
$API -p <project> corregir planes <id> <<< '{"dependeDe":[]}'                     # and removes it
$API -p <project> item planes <id> | jq '.dependeDe'      # each step with its desk and its person
$API -p <project> item gestiones <id> | jq '.destraba'    # the plans waiting on it
```

**On the web, a plan's desks read in THREE GROUPS**: **to do** is `pendiente`, **assigned**
holds `encargado` and `en-curso`, and **done** holds `entregado` and `hecho` —the delivered one
marked «awaiting your sign-off» and first within its group, since it is the only one that
needs the owner's hand—. They are the tabs of the by-type axis (`?estado=realizado`; the
older desk names, like `?estado=entregado`, open their group), each row's state label and the
pill in the plan's header; dropped plans leave the tabs for a link at the foot. **The model,
the API and the cycle keep the six desks as they are**: you write and read `encargado`,
`en-curso`, `entregado`, and the menu's dot with its hover names the exact desk.

**A plan also carries a dispatched job, end to end.** When a thinking session hands work
to a coding session, the plan is the handoff: its body is the brief, its `reporte` is what
came back, and its desk says whose hands it is in — `encargado` (the brief is in the body,
waiting for a session to take it), `en-curso` (a session took it; the note names its
worktree), `entregado` (the PR is open and the report written; waiting for sign-off), then
`hecho`. One plan is one PR. **The body and the report are a contract the server
enforces.** Entering `encargado` requires the body to carry nine sections as markdown
headings, each with content below — `# What changes` first: the plan's TL;DR in two to
four sentences: what it is about and who uses it, what that person lives today and what
they will live after, in their words and without code, with every name that needs the
conversation to be understood —a piece of the system, a field, «the second of three»—
explained on the spot or replaced by what it does (the server rejects backticks and
code blocks there with `seccionConCodigo` and a long one with `seccionLarga`; a `d2`
drawing is allowed and not counted; the why belongs in Context and the mechanism in The
idea) — then `# Source`: where the need came from, in two or three lines with its link and without code (the request, the requirement, the client's design or spreadsheet, a decision in the book, a bug or the error of a use case that we found before the client did, or the owner's words quoted with their date), written `[name](link) — what it says and why the change is needed` and `Owner, YYYY-MM-DD: «…»` for the owner's words; the server charges it like `# What changes` (present and with content, `encargoIncompleto`; no code, `seccionConCodigo`; within the ceiling, `seccionLarga`), and a plan that finds no source is taken to the owner before it is written, because without one it is not justified and may be over-engineering — then `# Task`, `# The idea`, `# Destination`, `# Context`,
`# Pattern to follow`, `# Scope`, `# Out of scope`; the Result shows the `# Source` section
under «Why» and reads «No source» when it is missing (`ficha.fuente` stays stored and is read
only as a fallback for a plan written before the section existed); plus the plan's `queEs`, its one-line
blurb for the lists, and its `visual` — what gets looked at in what it delivers (below).
Reaching `entregado` requires where the work went back to —`ficha.pr` for code;
`ficha.entregable`, the address of the piece, the commit or the campaign, for a content
job— and a `reporte` with seven sections: `## Done`, `## How it turned out`,
`## Evidence` with content, and `## Decisions along the way`, `## Frictions`,
`## To decide`, `## Pending out of scope`, which are always present and read "None" when
there was nothing to report — an absent or empty section is a 400, because a blank reads
as forgotten, not as answered. The door answers 400 naming everything missing at once,
with what each section states. **`## Evidence` is one line**: the checks that passed,
named, and the link to the review, where the detail lives — the door measures its visible
text, each link counted by its text, and bounces a longer one. **`## Decisions along the
way` records only what departed from the plan or added something the reader would want to
know, told for them**: each item is two short sentences, what was decided in bold and then
what changes for whoever uses the system, in their words, with no code (the door bounces it)
and no internal names. **The bold stands on its own**, because the Result's confidence index
shows only it: it names the thing with the minimum context for someone who didn't follow the
work —what it is, where it shows or when it runs—, what was decided and why. The test: whoever uses the system notices the difference; when they
don't —how something was named, how a conflict was solved— it's implementation and goes in
Done, and how the session worked goes in Done or Frictions. The plan's Result shows a confidence index on top with what was decided, and
a recorded decision asks the reader to review by hand. On a round, the report gets a `## Round N` block on top with the sections one
level down (`### Done`, …); the door enforces the contract on that newest round. Its
sections split in two kinds: the ones of the round tell only what this round did (Done,
Evidence, Decisions along the way, Frictions), and the state ones are rewritten whole (How
it turned out, To decide, Pending out of scope say how the work stands TODAY). **How it
turned out is written as if the PR had a single delivery**: what the whole merge brings, never
naming a round; what this round did goes in Done, and the door bounces a round named there
with 400 `seccionConRonda`.

**`# The idea` is the proposal, written as a proposal** — "the study would live in its
area": the present tense belongs to git. It carries the box diagram and the vertical
sequence diagram when the plan adds a new path, and reads "None" for a rename or an
adjustment with no new mechanism. **`## How it turned out` speaks to the person, like
`# What changes`, and is its pair on delivery**: what happens once the work is merged, in the
words of whoever uses the system and with no code, and what runs after the merge — a
reindex, a deploy, a manual step. The door measures it on delivery, on the round that
arrives, with the same rule as `# What changes`: a backtick or a fence other than `d2`
answers 400 `seccionConCodigo`, and going past its four-sentence ceiling answers 400
`seccionLarga`. The technical mechanism lives in the code, the PR and the review. One reads
like this: "Each trip in the search index is stored with its seasons, and the listing
counts how many routes fall in each. The seasons reach the search with the next catalogue
reindex, after the merge." Diagrams follow the house dialect, on top of the
`a1`..`a4` fills and `l1`..`l4` strokes: `entrada` and `salida` mark where the path starts
and where it lands —the only coloured boxes in a path—, `carril` groups by who —a
container whose label reads «01 / Name», drawn as a dashed frame—, `principal` marks the
path that matters and `lateral` what departs from it, and a box reads in three lines,
`"Name\nwhat it does\ntag"`. **They are drawn in the house stroke**: d2's sketch mode, the
line by hand in ink, the page's font in bold, the boxes on the paper, and colour at the
path's entry and exit. The page of a delivered plan reads as steps in
time — «Plan · Round 1 · … · Result» — and the Result is the reading before the merge,
most important first: the confidence index worked out on reading — «High confidence» in
green, or «Review it» with the four signals and the failing ones in ink (differs from what was
asked or no review, no source, made decisions, alerts), each with its content on the same page
—, `## How it turned out` under «What happens on merge» with the flows the review drew and
what improves, changes, stays or breaks, «Why» with the source that backs the change, the Alert (`## To decide`) when there is one, with each point's title in view
and its position and evidence folded, the cost, and the detail folded — Done with the round's request, Evidence, Decisions, Frictions, Pending with
Out of scope, and «How the AI worked». A point of `## To decide` is a numbered item with its
title in bold and four labelled sub-bullets — `- **What was found and where**: …`,
`- **What depends on the answer**: …`, `- **What was looked at**: …`, `- **Position**: …` —:
the Alert keeps the title in view and folds the position and the evidence. Diagrams are written in `d2` and travel compiled, in
`diagramas`: the plugin compiles them with the house drawing (`bitacora-diagramas <
body.md`, from any project; `d2` installed is all it needs), which fails naming any block left uncompiled, and on delivery they
add to the ones the item already has; each save keeps the drawings some block of its text names, in
any layer, and drops the rest. **The door compiles a block that arrives without its
drawing**, with `d2` in WebAssembly and the same house stroke: a block `d2` rejects answers
400 `diagramaNoCompila` with `d2`'s error —its `line:column` counted from the block's first
line, header directives included— and the block named, and one written in another language
answers 400 `lenguajeDeDiagrama` with the rule — diagrams here are written in `d2`, which is
the one the page tints with the house colours. The door compiles blocks of up to 20000
characters, each within 10 seconds: one past the cap or the deadline answers the same
`diagramaNoCompila` saying which, and is split into smaller drawings or compiled on your
machine with `bitacora-diagramas` and sent in `diagramas`. Each request draws up to 60000
characters across its blocks without a drawing, within 20 seconds for all of them and up to
4 MB of SVG: a request past one answers the same `diagramaNoCompila` saying which and at what
block, and is written in parts with the item's `PATCH` —each patch draws only the new blocks— or
compiled on your machine with `bitacora-diagramas`. That also covers the body you
REWRITE: a drawing is paired by the hash of its block, so touching one line of the code asks
for a new drawing. Recompile the whole body and send what the CLI prints in the same `PATCH`,
where it also warns when a drawing is wider than the paper; without `d2` installed, send the
blocks as they are and the door draws them.

**What it cost to build travels as data, in `consumo`.** One batch per round: each
engine's tokens —input, output, cache read, cache write— with the price per million that
ruled that day, and the day that table was checked (`preciosDe`). The price rides along
with the tokens because prices move, and what a closed plan has to answer is what it cost
WHEN it was built — that is what budgets the next job like it. The cost is derived on
read, so it is never sent. Each delivery ADDS its batch to the earlier ones, so a second
round declares its own without reading the first, and `ronda` names which round a batch
belongs to, so a round that arrived in two batches counts as one. `item planes <id>`
returns it summed per engine, with cost and tokens resolved.

**`visual` says what gets looked at in what the plan delivers, decided at design time.**
`ninguna` when nothing on a screen changes (backend, data, infra, scripts, tests, harness, a
refactor); `captura` when something on screen changes and the right result is already
written (a fix, a text, a configuration, data, a style that exists elsewhere, whatever an
ASK, a Figma file or a recorded decision already settled): whoever looks captures the
before and the after, and they sit at the foot of the plan as evidence; a state that has to
be manufactured to be seen is seeded through data, and in a tenant with a `qa` front QA
seeds it; an app's feature plan is `captura` too, and its screens go into the check of the
release plan that carries it. `chequeo` when **the plan publishes** —its sign-off is the
release to production: on a website, the merge of its PR; in an app, the store release or
the over-the-air update— something on a surface the project's instructions put under check,
or leaves open **a design decision that is only made by looking**, named in one line of its
body: a visual check is opened declaring this plan, the person answers it, and **signing
off waits for it**. **The check belongs to the plan that publishes** (Fran, 2026-12-10:
«por cada publicación osea antes de que algo vaya a produccion puede ser front tmb» —for
every publication, before anything goes to production, front end included—; «en app es un
release o un ota update en front es un merge» —in an app it is a release or an OTA update,
on the front end a merge—). **Where the instructions name no surface under check, whatever
shows is `captura`**, also where the push deploys. The door holds the rule: a check is
born declaring a plan with `visual: chequeo` that is not signed off yet (400
`chequeoSinPlan`, `planSinChequeo` or `planCerrado`). **Signing off waits for the check**,
through the API and on the web: with an open check, or with none —or only dropped ones—,
`firmar` answers 400 `firmaEsperaElChequeo`, naming each open check with its link and the
two ways out with their full commands. An open check on the plan makes the sign-off wait
whatever its `visual` says, and a plan with `visual: chequeo` reaches `hecho` through its
sign-off: creating it as `hecho` answers the same 400. With an answered or applied check it goes through,
and the answered one moves to `aplicado`. **The person's OK in the chat skips the wait**
(Fran, 2026-12-10: «con un ok en mi chat se tiene que poder saltear» —an OK in my chat has
to be able to skip it—), and each OK keeps their words verbatim: if they approve what they
saw, `aplicar-chequeo <id> --en-la-sesion "<their words>"` and then `firmar`; if they say to
sign off without looking, `firmar <plan-id> --sin-chequeo "<their words>"`, which keeps
those words in the plan's history and closes the open check as `descartado` with the note
«firmado sin mirar: «<their words>»» (signed off without looking). On the web, the
sign-off band links the check and offers «Sign off without the check». The guiding
question: *does this plan's sign-off take something on a surface under check to
production, or is there a design decision that is only made by looking?* → `chequeo`;
*does it show, and is the right result already written?* → `captura`; *nothing on
screen?* → `ninguna`.

**And its review runs whole on the builder's side.** The review checks compliance and
produces two things: the FIX, a breach of the law —gross, with its Blocking row, or of
style—, and the ASK, what has more than one reasonable way out. The session that builds
loops review → fix while a round brings a gross FIX: the applied gross FIX asks for another
round, since one fix can bring another, the batch of style and tests is applied and closes the
loop —each account can set in «The review» of its instructions that every FIX asks for
another round—, and the round that reaches the cap with a gross FIX still open says so in the
report and leaves its row in Harness. On finishing it gives each result
its fate and uploads the review with its findings (`bitacora-api review <file.md> --pr … --hallazgos
findings.json`): on its own PR the applied FIX goes `aplicado` with its `commit` (Harness), the
ASK `diferido` (nit), the FIX outside the plan's Scope `diferido` and also into
«Pending out of scope», and the blocker the verification refutes `no-se-sostiene` with its
`porque` (Harness). The session that signs off reads the report, which says what was fixed and
what went to nit; «To decide» carries what the plan itself could not decide. A
finding's fate changes with `bitacora-api hallazgo <id> '{"suerte":"…"}'` —`plan` with the
`plan` that took it, `diferido`, `no-se-sostiene` or `descartado` with its `porque`, and
`aplicado` with its `commit` for a FIX—, and `bitacora-api hallazgos --bandeja nit|harness`
lists what each accumulator holds, each with its id.

```json
[{"tipo":"fix","accion":"1","clase":"comment-that-repeats-the-code","titulo":"the comment at x.ts:41 repeats the line below",
  "rule":".claude/rules/style.md §Comments","archivo":"src/x.ts","peldano":"mecanico","grosero":false,"suerte":"aplicado","commit":"<sha>"},
 {"tipo":"ask","accion":"2","titulo":"is the region searched as a facet?","contexto":"the index already stores it, and no screen filters by it",
  "suerte":"diferido"}]
```

**And a plan carries REQUESTS between sessions — the short round trip between
specialists.** The fronts of a project have roles (the one who builds, the one who looks
—QA: devices, captures, tests, the visual check—, the one who produces content), and small
work travels between them: the session that builds needs to SEE a screen mid-work and the
device belongs to another front; at close, that front produces the visual check on the PR.
A request is a sub-item of the plan (`plan.pedidos[]`), numbered inside it, read at the
foot of its page under «Between sessions» and nowhere else: it leaves a record without
taking a line of the home, the menu or the timeline. It carries `rol` (who takes it),
`que` (what is needed, one sentence), `sobre` (the branch or PR; defaults to the plan's
ficha), `aparato` (the device, when it matters) and `de` (the front that asked; defaults to
the plan's destination); it is born `abierto`, the role marks it `tomado` and closes it
`listo` with what came back —`nota`, `adjuntos` (the paths the upload returned) and
`chequeo` (the id of the check it opened)—; `descartado` belongs to whoever asked. The
message between sessions carries only the link; the record is the request.

```bash
$API -p <project> pedido <plan-id> <<'JSON'
{"rol":"qa","que":"The shelf with an empty store and with three products, on the phone","sobre":"feat/shelf","aparato":"the Galaxy"}
JSON
# → numero and enlace (the plan page with the request's anchor): send ONE line to the role's front
#   with the plan id and the link — «Request 2 of plan <plan-id> «<title>»: <link>» — since the taker's commands name the plan by id
$API -p <project> pedidos --rol qa                 # the role's tray: live requests across plans, each with its plan
$API -p <project> pedido <plan-id> 2 tomado
$API -p <project> pedido <plan-id> 2 nota "Halfway: the empty shelf is captured"   # a line on a live request, without moving it
$API -p <project> pedido <plan-id> 2 listo <<'JSON'
{"nota":"Both screens on the Galaxy, on feat/shelf at its last commit.","adjuntos":["<place>/shelf-empty.png","<place>/shelf-three.png"],"chequeo":"<id, when the request was the visual check>"}
JSON
$API -p <project> pedido <plan-id> 2                # what came back, each attachment with its address
$API -p <project> bajar <place>/shelf-empty.png      # downloads an attachment with your key
$API -p <project> pedido <plan-id> 2 descartado     # when it stopped being needed
```

```bash
$API -p <project> encargados                 # what can be taken · also: en-curso · entregados
$API bandeja                                 # without -p: every project this machine holds a key for
                                             # consultations in the person's hand or the client's, each with its `mano` and `falta`;
                                             # the client's come last, with the days they have waited
$API -p <project> tomar <id> "worktree …"    # → en-curso; the note also lands in ficha.destino
$API -p <project> entregar <id> <<'JSON'
{"reporte":{"en":"## Done\n…\n\n## How it turned out\n…\n\n## Evidence\n<one line: checks green, guardian score, review verdict with its link>\n\n## Decisions along the way\nNone\n\n## Frictions\nNone\n\n## To decide\n…\n\n## Pending out of scope\nNone"},
 "diagramas":[],
 "ficha":{"pr":"https://github.com/…/pull/…","rama":"…"},
 "consumo":{"ronda":1,"preciosDe":"YYYY-MM-DD","modelos":[{"modelo":"…","entrada":0,"salida":0,"cacheLectura":0,"cacheEscritura":0,"precio":{"entrada":0,"salida":0,"cacheLectura":0,"cacheEscritura":0}}]},
 "nota":"PR open, one point to decide"}
JSON
# a content job closes with "entregable":"<the piece's address>" in the ficha instead of "pr"
$API -p <project> firmar <id> "PR merged"    # → hecho; with visual: chequeo it waits for its check (400 firmaEsperaElChequeo)
$API -p <project> firmar <id> --sin-chequeo "<their words>" "PR merged"   # the person said in the chat to sign off without looking
$API -p <project> devolver <id> <<'JSON'
{"cuerpo":{"en":"<the whole body, with a new ## Round 2 at the end>"},"nota":"back: why"}
JSON
```

**A plan that waits for its moment carries its trigger in the body**: what wakes it up
and why today is not the day. That is what the old model called a deferred decision — a
pending item with a trigger is work that waits, and the type that waits is the plan.

```bash
$API -p <project> plan <area> <<'JSON'
{"titulo":"Decide where the axis rule lives","cierraEn":"the schema PR",
 "queEs":"…","visual":"ninguna","modelo":"opus","esfuerzo":"high",
 "cuerpo":{"en":"# What changes\n…\n\n# Source\n…\n\n# Task\n…\n\n# The idea\n…\n\n# Destination\n…\n\n# Context\nWhat wakes this up: Pete's second localisation proposal. The analysis so far: …\n\n# Pattern to follow\n…\n\n# Scope\n1. …\n\n# Out of scope\n…"}}
JSON
```

Dropping goes through the same door as finishing:
`$API -p <project> mover planes <id> <<< '{"estado":"descartado","nota":"why it stopped applying"}'`.
`$API -p <project> tipo planes` returns everything; `abiertos planes` leaves only the front.

## Simulations — the experiment before adopting a change

Before a change in how the project works gets adopted — a harness piece, a process, a
tool, a model — it gets **simulated**: the same items —the **sample**— down two or more
**arms**, with a **rubric** and a **success criterion written BEFORE running**, and a
**person grading at the end**. The simulation is a piece of its topic's area, like an
analysis, and a decision in the area's book ratifies what it showed.

**The run produces and the grading decides, and they have different owners.** The session
designs, runs the arms and leaves the **outputs** — what each arm produced for each item.
The person approves the design, grades the outputs **blind** — as "Option 1" and "Option
2", in an order that mirrors from one item to the next, the arm names hidden until the
end — scores each with the rubric, picks the right one, and concludes: whether each
expectation was met, whether the criterion held, and the verdict. **The API refuses the
person's part** (approving, grading, marking expectations, concluding) and names the web:
an experiment where whoever ran the arms grades it proves nothing.

**Its states carry that split.** `disenada` is the session's proposal; `aprobada` is the
person **fixing the design** — hypothesis, criterion, sample, rubric and expectations stop
accepting changes; `corriendo` is the session leaving outputs, links and cost per arm;
`calificando` is the simulation **waiting for the person** — all outputs are in; `concluida`
is her verdict. The server charges at every door: running requires approval, moving to
`calificando` requires every output, and the person's fields answer 400 over the API.

**Grading is done on the web, item by item.** The simulation's page shows a band when it
waits for you; the grader walks you through the sample: both outputs side by side, the
rubric with its anchors under each, which one is right at the foot, and the close at the
end. Whether the total favours an arm is derived from what you scored — including
criteria where lower is better, which the rubric declares.

**Registering one and running it** — the session's doors, the same as the owner's:

```bash
$API -p <project> simulacion <area> <<'JSON'
{"titulo":"…","hipotesis":"what we believe will happen",
 "criterioExito":"metric, threshold and what disqualifies — written BEFORE running",
 "brazos":[{"clave":"A","nombre":"the proposed path","comoCorre":"model and mechanics"},
           {"clave":"B","nombre":"today's path","comoCorre":"model and mechanics"}],
 "muestra":[{"clave":"readme","nombre":"engine/README.md","queEs":"what verifiable fact it holds"}],
 "rubrica":[{"clave":"fidelity","nombre":"Fidelity","escala":{"min":1,"max":5},"mejor":"alto","ancla":"what each value deserves"},
            {"clave":"invented","nombre":"Invented facts","escala":{"min":0,"max":5},"mejor":"bajo","ancla":"each claim the code contradicts"}],
 "esperados":[{"texto":"verifiable expectation"},{"texto":"verifiable expectation"}],
 "cuerpo":{"en":"# The design\n\n## The judge\nthe person, blind, on the web\n\n## What disqualifies\n…"}}
JSON
# the person approves on the web — then:
$API -p <project> correr <id> "where it runs"               # → corriendo (400 without approval)
$API -p <project> salidas <id> <<'JSON'
[{"brazo":"A","item":"readme","texto":"what A produced for readme, whole, in markdown"},
 {"brazo":"B","item":"readme","texto":"what B produced for readme"}]
JSON
$API -p <project> brazos <id> <<< '[{"clave":"A","enlaces":{"compare":"https://…"},"consumo":{"preciosDe":"YYYY-MM-DD","modelos":[…]}}]'
$API -p <project> faltan <id>                               # which arm/item pairs still lack an output
$API -p <project> lista <id> "all outputs are in"           # → calificando (400 naming missing outputs)
# … the person grades on the web …
$API -p <project> calificacion <id>                         # what she decided: matrix, choices per item, expectations, verdict
```

`item simulaciones <id>` returns the grading matrix derived from what the person scored —
the mean per arm and criterion, items chosen per arm, the normalised total — plus each
arm's cost and the run's dates. Nobody writes the matrix by hand.

## The Consultation — something that holds something up

**A consultation is an OPEN DECISION**: the whole frame of a trade-off —what it holds up,
the options with what each implies, the recommended one with its why— and who decides it.
The session that analyses opens one when it reaches a decision that waits on someone else,
with `decision <area>` and no verdict (§Decisions), and **several gather in a BATCH**: the
person answers them in one go, on one page, and the batch takes a single row on the home
page. Each one also has its own page, `/<project>/punto/<id>`.

| `decide` | Who decides it | How it is answered |
|---|---|---|
| `fran` | the person | on the web: **accepts** the recommended option in one click, **rejects** it saying what goes instead —or picks another option in one click—, or **asks for more context** when what is written is not enough |
| `cliente` | the client, with the person as go-between | the person takes it to the client and marks it with «I asked the client», which dates its `preguntadaAt`; then loads on the web what the client answered: their words, the option they chose and where they said it |
| `sesion` | the session | `decidir <id> "<verdict>"` |

**The answer that decides it moves it to `decidida`, with its verdict**: the recommended
option when accepted, what goes instead when rejected, what the client answered. Asking for
context leaves it open with that answer and hands it back to the session, which rewrites it
with what was missing (`corregir <id>`); the request stays in `pedidos` as a record. **The
answer belongs to the person and enters through the web**: over the API it returns 400.

**Every option is picked in one click.** With `recomiendo` —the POSITION of the recommended
one, `0` is the first— tapping it accepts, and tapping any other rejects leaving that option
written as what goes instead. What the session reads when applying is the name of the
chosen option, exactly as it wrote it, so **write each option's `titulo` as the instruction
you will carry out** rather than as a label. When you rewrite `opciones`, send `recomiendo`
again: the list is replaced whole, and the door answers 400 when the index points outside it.

**It is read in one pass, and written in that order.** The page draws the title, **«What is
blocked»** (`bloquea`), **«Where it comes from»** (`cuerpo`) and **«What is chosen»** —the
options as a lettered list, the recommended one carrying its badge and its `recomendacion`—
with the buttons. The
`cuerpo` opens with the problem in one or two sentences, then one short subheading per front
with bullets underneath, tables for compared values, and the code references last, under
`### In the code`. What is SEEN —a screen, a component, a state— opens the `cuerpo` with its
capture: `capturar "$PLACE" <file…>` returns its path, the decision declares it in `capturas`
and the `cuerpo` shows it with `![what it shows](/adjunto/<path>)`. What each answer changes
goes in its option's `implica`, and `"flujos":["<slug>"]` names the runs it touches.

**The batch.** `tanda <area>` opens it empty with its title and its `queEs` —what it holds
up and what happens with what is decided, in a sentence or two: all the context the person
reads before the first one— and answers its id. **Each consultation that joins names it with
`"tanda":"<id>"`**, when opened or later with `corregir <id>`. A batch mixes hands: the
person's, the client's and the session's together. Its address is that of any piece of the
area, and a `#p2` in an older link lands on its decision's fold. **The batch's desk comes
from its decisions, by itself**: `abierta` (`por-preguntar` in a client question) while any
is open; `preguntada`, in a client question, when every open one is the client's and has gone
out; `contestada` (`respondida` in the client's) when none is open and a decided one waits to
be applied; `aplicada` when all closed with one applied; `descartada` when all were dropped.

**Whose hand it is in, the server serves.** Every decision read —`tipo decisiones`,
`abiertos decisiones`, `item decisiones <id>`— carries its `mano` and its `falta`: `persona`
for the open one of `fran`, the client's one still to be taken to them (`falta` `preguntar`,
with its `para`) and an inherited open one without `decide`; `cliente` for the client's one
once taken, with the days it has waited; `sesion` for one that asked for context, one the
session decides, and a `decidida` waiting to be applied. The hand belongs to what waits on
someone: the open ones and the decided ones. The home page reads that same hand in its
three rows —«Waiting on you», «In the client's hands», «In the sessions' hands»—,
and **a batch takes one row**, in its most urgent hand (person, then client, then session).

```bash
$API -p <project> tanda <area> <<'JSON'
{"titulo":"The record key and what goes into the index",
 "queEs":"Holds up the round that takes the record PR out of draft; with what is decided that round gets written."}
JSON
# → answers the batch id
$API -p <project> decision <area> <<'JSON'
{"titulo":"The key of each record","decide":"fran","tanda":"<batch id>",
 "bloquea":"the round that takes the PR out of draft: the record is written with its key",
 "opciones":[
   {"titulo":"Use Tour.id as the key","implica":"the permanent reference the contract declares; the records already there get reindexed once"},
   {"titulo":"Keep the route slug plus the tour slug","implica":"no migration today; a marketing rename orphans the record, and the tour slug can be null"}],
 "recomiendo":0,
 "recomendacion":"Tour.id: it is the permanent reference the contract declares, the three fronts agree, and the migration is a reindex that runs once",
 "cierraEn":"round 2 of the record plan",
 "cuerpo":"Today the record key is the route slug plus the tour slug. The tour slug can be null and marketing renames it when it adjusts the copy, so a rename orphans the record and the search serves a page that no longer exists. The contract declares Tour.id as the permanent reference, and the round 1 delivery left the question in «To decide»."}
JSON
# … the person answers on the web …
$API -p <project> decidido                       # what waits on the session: decided ones first, with their verdict and batch; those that asked for context; those it decides
$API -p <project> aplicar-decision <id> "round written"     # one decided → aplicada
$API -p <project> aplicar <batch> "round written"           # the whole batch: every decided one → aplicada; with any still open, 400 `sinContestar`
```

**What the client decides is a consultation with `decide: cliente`**, and the door requires
what the person sends (`preguntaIncompleta`): `pregunta` —the text ready to send, in the
client's words and language, with a copy button on the page— and `urgencia` (why it's
urgent), with `para` (YYYY-MM-DD) when there is a date. Its `cuerpo` is **what you need to know to
understand it without opening another piece**: today's situation, what the sources say and
where, the names and figures it uses; and every reference to another piece goes as a link,
or tells what that piece says. **Step one is CHECKING THE SOURCES**: the client already handed
material over, and what they wrote themselves is read before writing to them —asking anyway
spends the one thing the project can't replace, their time and the credit of whoever asks—.
`fuentes <area>,<alias>` says which ones there are and which one rules, and **one subagent per
source** —wide, independent readings— answers what each says about each question. What comes
back answered goes to the area's book as a decision already made, with its quote; what stays
open is what the client is asked, and its `cuerpo` says what was read and what stayed open.

```bash
$API -p <project> fuentes search,algolia         # step one: what to check against, in the order that rules
# … one subagent per source: what it says about each question, and where it says it …
$API -p <project> decision <area> <<'JSON'
{"titulo":"Do private tours go into the public catalogue?","decide":"cliente",
 "pregunta":"Should private tours be published on the website?",
 "urgencia":"the index demo is next week, and the index can't settle which records go in without this answer",
 "para":"2026-10-15",
 "bloquea":"the index can't settle which records go in",
 "opciones":[
   {"titulo":"They are published","implica":"they enter the index flagged as private, and the site's search shows them next to the rest"},
   {"titulo":"They are not published","implica":"they are filtered out before indexing, and reached only by direct link, as on today's site"}],
 "recomiendo":1,
 "recomendacion":"Not to publish them yet: the catalogue has no public price for private tours, and a listing without a price in search loses the sale",
 "cierraEn":"the index plan, and an entry in the record the client ratifies",
 "cuerpo":"The catalogue carries tours flagged private. The attribute register doesn't say whether they are published —it was read in full, and its visibility column doesn't name them—, and today's site shows them only by direct link. The new index has to settle which records go in before the demo, and the rule belongs to the client's business: what they sell in public and what through their own channel."}
JSON
# … the person takes it to the client and marks it on the web …
$API -p <project> corregir <id> <<< '{"preguntada":true}'   # or the session, when it knows it went out
# … the person loads what the client answered; the decision moves to «decidida» by itself …
$API -p <project> aplicar-decision <id> "to the index plan · the rule, to the client record"
```

**Earlier consultations.** Closed consultations and client questions read as always, with
their points —the earlier record, «The client decides» marks included—. The earlier routes
and verbs (`consulta <area>` with `puntos`, `consulta-cliente <area>` with `preguntas`,
`consultas`, `contestadas`, `respuestas`, `puntos`, `consultas-cliente`, `lo-que-contesto`,
`preguntas`, `preguntada`, `aplicar-cliente`) still answer, working on the batch's decisions,
and each one prints in a line which gesture is today's.

## The Visual Check — what gets approved by LOOKING

**A branch that changes what the end user SEES needs the owner to approve what they see**,
and that is not decided by reading. The consultation is the door for what is decided by
reading; this is the door for what is decided with the eyes: an ordered **run of steps**, one
screen each, and every step carries the screen under judgement, **its context** —when a user
sees it—, how you get to it, and **the step of the system's run it shows**, which places it in
its run. The person reviews it on the web one screen at a time, judges whether the screen is
understood and ships as it is, and answers each with two buttons:
**«Approve»** (`acepta`) —«this screen ships as it is»— or **«Reject»** (`rechaza`) —«it does
not ship like this», saying what does not work—; «I need more context», under «See details»,
hands the screen back to the session (`pide-contexto`).

| Field of the step | What it is |
|---|---|
| `titulo` | the screen or the moment, in a few words |
| `contexto` | **when a user sees this screen**: one line saying who, at what moment of the run and coming from where, in everyday words —«The merchant sees it when the welcome video ends, before the first step.»—, up to 90 characters, which the run shows whole on the phone. On the web it sits under the capture, next to the screen's title. **Mandatory on every screen that is born** |
| `queCuenta` | **the detail, optional**: what changed for the user, when the context alone does not seat the approver in that place. The web shows it as «What it shows», under «See details» (how to write it, below) |
| `duda` | **only on the highlighted screen**: what you saw on that screen and want the person to look at, in one line in the session's voice, up to 80 characters. It is what highlights it, and the web shows it in a box labelled «To look at closely», between the context and «See details» |
| `propuesta` | **only next to `duda`**: the change you would make, up to 120 characters. On a step without `duda` it is a 400 |
| `despues` | **the capture under judgement**: the screen as it ends up with the change. Always there |
| `antes` | that same screen on the base branch. **It arrives on its own when the step names its `pasoDelFlujo`** and that step of the run has a screen on its `dispositivo`: it is that step's current one. Correcting the step's `pasoDelFlujo`, `dispositivo` or `flujo` renews that «before» with the screen of what it names now. Otherwise it is **always there when the screen already existed**, also when the check approves what ships in a release: without it the page marks the screen «New screen». **Empty only when the step DEBUTS the screen**, which turns the judgement from «did it improve» into «is it right as it is» |
| `origen` | the screen you come from, with the control you tap marked on it |
| `gesto` | what you tapped to go from `origen` to `despues` — «tap Discount» |
| `entrada` | **the direct address the screen opens at**, instead of `origen` and `gesto`: for the step you reach by its URL —a state prepared in the database, a page that opens on its own—, so it says how you really get there |
| `flujo` | the slug of the run that moment belongs to |
| `pasoDelFlujo` | **the step of the run the screen shows**, by its id (`p1`, `p2`…, the ones `$API flujo <slug>` returns; the check's own steps are also called `p1…`, and this field names the run's). **Mandatory on every screen that is born**, with its `dispositivo`: without it, 400 `sinPasoDelFlujo`. **When the run does not have that moment yet, `$API editar-flujo <slug>` adds it in its place** —the steps travel with the `id` that `flujo <slug>` returns, and the one that is born goes without it— and the response answers its id. With it, `antes` arrives on its own from that step's current screen, and the plan's sign-off makes the approved `despues` current. An id the run does not have is a 400 `pasoDelFlujoInexistente`, and without `dispositivo`, `pasoDelFlujoSinDispositivo` |
| `dispositivo` | `escritorio` or `celular`: which device the captures come from, and which screen of the run it is. **Always there with `pasoDelFlujo`**, since the run keeps one screen per device: with it the `antes` of that step arrives, and the sign-off leaves the `despues` current on that screen of the run. The page shows the before and the after in the same place, whatever the device |
| `plan` | **the plan that changed this screen**, by its id, when it is a different one from the plan the check reviews: on the check of a release, the feature plan whose pull request changed it (how to build it, below). Without it, the screen belongs to the check's plan. It goes at creation and in a patch (below, what its correction keeps); an id the project does not have is a 400 `planDelPasoInexistente`, naming the step and the id |
| `propuesta` + `porque` on an earlier check | **a step without `contexto` belongs to an earlier check**: its `propuesta` is the session's recommendation, with its reason in `porque`, and it is corrected with the fields it carries (below, the two forms) |

**One screen, its context.** The `contexto` says when a user sees that screen: who they are, at
what moment of the run and coming from where, in everyday words —«The merchant sees it when the
welcome video ends, before the first step.»—. It is one line of up to 90 characters that seats
the person in the user's place, and what changed on the screen is read in the before and the
after and, when it needs telling, in `queCuenta`. The person judges whether the screen is
understood and ships as it is: «Approve» or «Reject».

**The highlighted screen carries its doubt, and it is the exception.** Highlight only the
screen where you have a real doubt —what you could not resolve without the person's eyes—,
written in `duda` in one line, and add in `propuesta` the change you would make. **The owner
answers the highlighted ones first and one by one, and the rest in one run** (the owner,
2026-12-10: «normally I approve everything and sometimes I find something that does not fit;
there I stop, leave feedback and reject, then I carry on»), so every extra highlighted screen
breaks their run. The highlighted screen is answered with the same buttons: accept says it
ships as it is seen, and reject says it goes with the change. The reason for the `propuesta`
lives in the `duda`.

**Accept and reject speak about the screen you see.** `acepta` says «this screen ships as
it is», and the plan's sign-off makes its `despues` the current screen of its step of the
run. `rechaza` says «it does not ship like this», with what does not work for the person as
mandatory text: the sign-off keeps the previous screen, and what was rejected is work for
the plan's next round, on the same branch. Asking for context returns the screen to the
session, which recaptures it or rewrites it with what was missing.

**What was answered is kept: an `abierto` or `contestado` check is corrected with `pasos`.**
What the person rejected comes back to them in the same check, with what they said in sight, and
the rest stays as they answered it. `$API -p <project> pasos <id>` adds screens —without `id`,
whole, as at creation—, corrects the ones already there —by their `id`— and withdraws the ones
left over —`{"id":"p7","retirar":true}`—:

- **A correction that names what the person looks at reopens the screen**: a capture
  (`despues`, `antes`, `origen`) or its place (`flujo`, `pasoDelFlujo`, `dispositivo`). Its answer
  moves to the end of `pedidos` and the screen waits for the person again, who sees it unseen on
  the front page and reads in its details what they said before. **An answered screen is
  recaptured under a new file name**, without `--reemplazar`, and the patch names that
  `despues`: its answer stays tied to the image the person saw until the patch reopens it.
  `capturar --reemplazar` is for a screen nobody has answered yet.
- **A correction that brings only text or the `plan` keeps the answer**: the `titulo`, the
  `contexto`, the `queCuenta`, the `gesto`, the `entrada` or the `plan`. The `plan` changes whose
  screen it is and leaves what the person looked at as it was, so a request for context also
  keeps waiting for the session. `{"id":"p3","duda":""}` takes a highlighted screen's `duda` and
  its `propuesta` away: it leaves the highlighted ones and keeps its answer.
- **Withdrawing keeps the screen with everything it had, its answer too, and takes it out** of
  the front page, the run, «Approve the N left», the counts and the sign-off; `visto` serves it
  with the date it was withdrawn in `retirado`. It is one-way. The page's order comes from the
  run, so adding and withdrawing are enough to reorder. `retirar` names the `id` (without it, 400
  `retirarSinId`), and the person's answer to a withdrawn screen gets 400 `pasoRetirado`.
- **The desk follows whoever holds the check**: a `contestado` one goes back to `abierto` when a
  screen without an answer appears —one that is added or one that is reopened—, and an `abierto`
  one moves to `contestado` when a withdrawal leaves everything decided, each move with its note
  in the history. With the check `abierto` again, the plan's sign-off waits for it once more. A
  patch that reopens a screen and closes to `aplicado` at once gets 400 `sinContestar`.

**Two forms, read from the data.** A step with `contexto` is of the new form, and **everything
that is born goes in it**. A step without `contexto` belongs to an earlier check: its
`propuesta` is the recommendation, with its `porque`, and accepting it with a text is a change
request —the check's read gathers it in `cambiosPedidos` (`{"paso","texto"}`)— that the
session does in the next round. **A stored step keeps its form**: one from an earlier check is
corrected with the fields it carries, and the screen in the new form comes in as a new step,
without `id`. The door checks what arrives, before merging it with what is stored, and gathers
every rule that fails into ONE 400, with its `clave` —the first one's— and its `detalles`, also
when a single rule fails:

| Key | When |
|---|---|
| `sinPasoDelFlujo` | a screen is born without `pasoDelFlujo`: the message points to `flujo <slug>` for the ids and to `editar-flujo <slug>` when the moment is missing |
| `pasoIncompleto` | a screen is born without `contexto` —or without a title, without `despues`, or, from the second screen on, without how you get there—, with each lack named, at creation and in a patch; a screen that arrives with `pregunta` and without `contexto` gets this 400 |
| `pasoDeOtraForma` | the patch brings `contexto` or `duda` to a stored step from an earlier check |
| `pasoConRecomendacion` | a step of the new form carries `propuesta` without `duda` —neither the one arriving nor the stored one— or carries `porque` |
| `pasoLargo` | the `contexto`, the `duda` or the `propuesta` pass their cap in some layer, with the field and its cap |

**Captures go up first and the step names them by their path.** Each one enters through the
attachments door —one upload per file, so a long check has no size ceiling— and `capturar`
returns each path: **no path is ever written by hand**, and the check's door verifies that
every one named exists as a file of the check's place and is an image. So the captures and
the check name the same place: the `hilo` of the plan the check reviews, which `item planes
<id>` returns. A mistyped path comes back as a 400 saying which, instead of showing up as a
hole where the owner had to decide.

**The context is half the value: which screen, of which run.** The check declares the runs
it verifies in `flujos` and each step names its own in `flujo`; with a single run declared,
the step inherits it. The door requires it, because a screen that does not say which run it
belongs to makes the approver reconstruct it. **And the navigation is paid from the second
step on**, in one of its two forms: `origen` with its `gesto` when you come from the previous
screen, or `entrada` when you reach the step by its address. The first step is spared, since
you enter it with no previous gesture. The form is the one that exists: an origin and a
gesture made up to pass the door tell the approver about a navigation the app does not
have.

**The context and the detail are written from the seat of the user who uses the screen.**
Whoever approves judges the screen by putting themselves in that place. The `contexto` says
who that user is and at what moment of the run the screen shows up for them, with the texts
and buttons as they appear on it; `queCuenta`, when it goes, says what they came to do and
what changed for them. «Slider», «card», «CTA» or a piece's internal name are words from the code.

**The check's `queEs` is one line for the owner**: what is looked at and what for, with the
device when it matters to judge; a step captured on another device says so in its `titulo`.
**The capture's technical trail goes to the «Evidence» of the plan's report**, which links the
check in its line: the PRs, the commits, the branch, the port, the paths, the device serial,
the script or skill that captured and how the test account was set up — including the
provenance line a project's capture skill produces. **The test before uploading**: read it as
the user looking over your shoulder; every word that needs the repo to be understood gets
rewritten.

Written from the code:

> `contexto`: «Four-column grid with the 20% warning (PR #125).»

The same step, written from the user:

> `contexto`: «The merchant sees it when creating a custom prize, while picking the percentage.»
> `queCuenta`: «You are setting up a game that already has a 20% discount and went in to
> create a custom prize: you pick the percentage with the bar or by tapping one below, and
> since the 20 is already in the game, it warns you in red «You already have a 20% discount».»

**The check is born declaring the plan it reviews** (`plan`, the plan's id, at creation):
that is what ties it to the PR it approves, and the door asks that plan to exist, to have
asked for `visual: chequeo` and to be still unsigned (400 `chequeoSinPlan`, `planSinChequeo`
or `planCerrado`). **The check belongs to the plan that publishes** —the one that takes
something on a surface under check to production, or leaves a design decision that is only
made by looking— (§The Plan, `visual`); what is already written, decided or outside is
looked at with captures at the foot of its plan. The plan lists it in its access strip as
«Check», its page links it from the request that opened it, and **the plan's sign-off
waits for it**: with an open check, or with none, `firmar` answers 400
`firmaEsperaElChequeo`; with the answered one it goes through and leaves it `aplicado`. The
open one closes as `descartado` with the sign-off only when the person gave the OK to sign
off without looking —`firmar <plan-id> --sin-chequeo "<their words>"`, or the «Sign off
without the check» button on the web—, with the note «firmado sin mirar: «<their words>»».
The check's page says at the top which plan it reviews.

**And each screen says which plan changed it.** The check of a release —an app release, an
over-the-air update, a front-end merge— hangs from that release's plan and gathers screens that
different plans changed: each one names in `plan` the id of the feature plan whose pull request
changed it (`$API tipo planes` lists them with their ids), and the one that names none belongs
to the check's plan. The check's read and `visto` serve it resolved on every screen and every
requested change —`plan: {id, titulo, enlace}`—, and the page names it under the screen's «See
details», with its link, when it is a different one from the check's. **What the person rejects
goes back to that screen's plan**: the rejections of the current screens —the ones `visto`
returns without `retirado`— are grouped by their `plan`, and each plan opens its round with its
own.

```bash
$API -p <project> chequeo "$PLACE" <<'JSON'
{"titulo":"Release: the wall and the new intro",
 "queEs":"The screens that change in the release, to approve them before publishing it.",
 "plan":"<id of the «Release: …» plan>",
 "flujos":["sign-up-wizard"],
 "pasos":[
   {"titulo":"The intro, with the new video",
    "contexto":"The merchant sees it on opening the app for the first time, before sign-up.",
    "despues":"<place>/intro-after.png",
    "pasoDelFlujo":"p1","dispositivo":"celular",
    "plan":"<id of the feature plan that changed it>"}]}
JSON
# what the person rejected, grouped by the plan that changed each screen: one round per plan
$API -p <project> visto <id> | jq '[.pasos[] | select(.decision == "rechaza" and .retirado == null)] | group_by(.plan.id) | map({plan: .[0].plan, pasos: map({id, comentario})})'
# a screen's plan is corrected by its id
$API -p <project> pasos <id> <<< '{"pasos":[{"id":"p1","plan":"<id of the plan that changed it>"}]}'
```

**And the sign-off renews the screens of the runs**, because that is when the change ships.
Each step with `pasoDelFlujo` approved as it was seen —the accepted one, and on an earlier
check the one accepted with no text; or unanswered on a check already `aplicado` with the
session's OK— copies its `despues` into the run's folder as that step's current screen, with
the sign-off's date, the plan and the check it came from. The rejected one, the one that
asked for context, the one accepted with a change request on an earlier check and a check
closed «firmado sin mirar» leave the previous screen. The response of `$API firmar <plan-id>`
names what it made current in `pantallas.vigentes`; in `pantallas.salteadas`, the one that
did not make it, with its `porque` —`pasoInexistente`, `flujoCambiado` or `flujoInexistente`
when the step or its run left or changed in between, and `sinArchivo` or `noSeCopio` when the
«after» could not be read or copied—; and in `pantallas.repetidas`, the approved one of a
screen that another step of the same sign-off made current. When several approved steps show
the same screen, the sign-off tries them with the newest check first and, within it, **the
screen that was added first** —the first one of that moment—, and the next one goes through
when the previous one's file fails. A withdrawn screen stays out. The one that changed step is
recaptured with `capturar-paso`.

Captures come from wherever the session works —Playwright on web, of the visible screen and
at double density (`deviceScaleFactor: 2`) so the small print reads sharp at 100% in the
viewer, the same URL against the base and against the branch's preview, which is where the
`antes` comes from when the run's step has no screen yet; the device or the simulator on
mobile, walking the run—; the type is indifferent to which of the two produced them.

| Who | What they do | Through |
|---|---|---|
| The session | uploads the captures; opens the check with its steps; **verifies it before sending the link** —a subagent compares each pair: the before and the after are the same screen at the same size, what the step asks to approve is in sight, no defect shows, the captures come from committed code—, and whatever fails is recaptured through `pasos`; **adds, corrects and withdraws steps** while it is open or answered; **recaptures** the one that asked for more context and the one the person rejected; **applies** it when it took what was approved and carried what was rejected to the next round, or when the person gave it the OK in the chat | the API: `capturar`, `chequeo`, `pasos`, `aplicar-chequeo` (with `--en-la-sesion "<their words>"` for the OK in the chat) |
| The person | opens the check's front page —each run is a card with its name and the grid of its thumbnails— and goes through **one screen at a time**, highlighted ones first: **«Approve»** moves on to the next, **«Reject»** asks «What doesn't work for you?», and «I need more context» sits under «See details»; «Approve the N left» approves in one tap the screens of a run that are not highlighted. With the last decision the check moves to `contestado` by itself. Or gives the OK in the session's chat, which answers it whole | the web, on the check's page, or the session's chat |

| Desk | What it is | Who moves it |
|---|---|---|
| `abierto` | waiting for the person's eyes — or for the session, when what is left undecided asked for more context | it is born here, and returns here if the person sends a step back on one decided whole, or the session adds or reopens a screen |
| `contestado` | every current step decided: the signal for the session | the server, with the last decision or with the withdrawal of the last screen left |
| `aplicado` | the session took what was approved: rejections —and on an earlier check the requested changes— are the next round of the plan, on the same branch | the session, with `aplicar-chequeo`; the session on an open one, with the OK the person gave it in the chat (`aplicar-chequeo <id> --en-la-sesion "<their words>"`, which keeps those words in the history); or the plan's sign-off on an answered one |
| `descartado` | it stopped applying, with its reason | the session, or the plan's sign-off on one still open with the person's OK to sign off without looking (`firmar <plan-id> --sin-chequeo "<their words>"`, or the «Sign off without the check» button on the web), with the note «firmado sin mirar: «<their words>»» |

```bash
# 0. The place: the plan's own.
PLACE="$($API -p <project> item planes <plan-id> | jq -r .hilo)"

# 0b. The ids of the run's steps, with the current screen of each one in `capturas`.
$API -p <project> flujo sign-up-wizard | jq '{pasos: [.pasos[] | {id, que}], capturas}'
# The moment the run does not have is added in its place, and the response brings its id:
# $API -p <project> editar-flujo sign-up-wizard <<< '{"pasos":[{"id":"p1","que":"…"},…,{"que":"the new moment"},…]}'

# 1. The captures go up and return their path: that is what the step names them by.
$API -p <project> capturar "$PLACE" step1-after.png step2-before.png step2-after.png step3-after.png
$API -p <project> capturar --reemplazar "$PLACE" step1-after.png   # a name already taken in the place returns 409 adjuntoTomado; the same capture of a screen nobody has answered, redone, goes up with --reemplazar
# → {"step1-after.png":"<place>/step1-after.png", …}

# 2. The check, with its run, the plan it reviews and its screens: each with its context and
#    its step of the run, and the third highlighted with its doubt and the change you would make.
$API -p <project> chequeo "$PLACE" <<'JSON'
{"titulo":"The prizes step of the sign-up wizard",
 "queEs":"The sign-up with the prizes in another order and the total at the foot.",
 "plan":"<the id of the plan it reviews>",
 "flujos":["sign-up-wizard"],
 "pasos":[
   {"titulo":"Data, with Continue pinned to the foot",
    "contexto":"The merchant sees it while entering their details at sign-up, with the keyboard open.",
    "despues":"<place>/step1-after.png",
    "pasoDelFlujo":"p3","dispositivo":"celular"},
   {"titulo":"Prizes, with the total at the foot",
    "contexto":"The merchant sees it after entering their details, when choosing the prizes.",
    "queCuenta":"You picked your prizes and at the foot you see how many you have: the summary now adds them up.",
    "origen":"<place>/step1-after.png","gesto":"tap Continue",
    "antes":"<place>/step2-before.png","despues":"<place>/step2-after.png",
    "pasoDelFlujo":"p4","dispositivo":"celular"},
   {"titulo":"The summary, with the sound button",
    "contexto":"The merchant sees it at the end of sign-up, when the video sums up what they set up.",
    "duda":"The sound button covers the end of the title.",
    "propuesta":"Move the sound button below the video.",
    "entrada":"/signup/summary",
    "despues":"<place>/step3-after.png",
    "pasoDelFlujo":"p5","dispositivo":"celular"}]}
JSON

# 3. … the person answers screen by screen on the web; the check moves to «contestado» by itself …
$API -p <project> visto <id>     # screen by screen: what shipped as seen, what was rejected and with which comment
# They rejected p2, and rejected p3 copying its proposal. p2 is redone and recaptured under a
# new name, so its rejection stays with the image they saw; p3 goes out, and its version with
# the sound button below comes in as a plain screen:
$API -p <project> capturar "$PLACE" step2-after-2.png step3b-after.png
$API -p <project> pasos <id> <<'JSON'
{"pasos":[{"id":"p2","despues":"<place>/step2-after-2.png"},
          {"id":"p3","retirar":true},
          {"titulo":"The summary, with the sound button below",
           "contexto":"The merchant sees it at the end of sign-up, when the video sums up what they set up.",
           "entrada":"/signup/summary","despues":"<place>/step3b-after.png",
           "pasoDelFlujo":"p5","dispositivo":"celular"}]}
JSON
# naming the despues reopens p2, with its rejection in `pedidos`; p3 stays stored, off the page;
# p4 is born; and the check goes back to «abierto», in the person's hands. A step from an earlier
# check is corrected with the fields it carries (`contexto` or `duda` there is a 400 pasoDeOtraForma)
# … the person answers what came back, and the check moves to «contestado» again …
$API -p <project> aplicar-chequeo <id> "round 2 written in the plan · the summary screen rebuilt"   # → aplicado

# The person gave the OK in the session's chat: that answers the check, open or answered.
$API -p <project> aplicar-chequeo <id> --en-la-sesion "go ahead, it looks right"   # → aplicado, with their words in the history
# without the OK, an open one answers 400 sinContestar naming both ways out; an empty OK, okVacio

# The plan's sign-off waits for its check: with an open one, or none, 400 firmaEsperaElChequeo.
$API -p <project> firmar <plan-id> "PR #212 merged"
# The person said in the chat to sign off without looking: their words stay in the sign-off and in the check.
$API -p <project> firmar <plan-id> --sin-chequeo "sign it off, I saw it on the phone" "PR #212 merged"
```

**When you open a check and not a consultation.** The check is for what is decided with the
eyes: a screen, a component, a run of the app. The consultation is for what is decided by
reading: a vocabulary, a key, a path between two. One plan can open both, and each goes
through its own door.

**The decision belongs to the person and enters through the web**, same as the consultation:
`respuesta`, `respuestas` and the `contestado` desk answer 400 through the API, naming the
web. The session corrects a decided step with the rule above, and recapturing the one that asked
for more context is how the request is answered. And the page resolves what no hand-pasted
markdown does: **the front page**, with each run and its thumbnails —numbered— where each
screen shows its state by the colour and mark of its thumbnail (unseen, a neutral frame; approved, green with a tick; rejected, orange with a cross; asked for context, its
colour and mark; the highlighted one, the accent with the eye, and the colour of its answer
once answered); each card carries the run's name, with its green tick when all its screens
are approved, and «Approve the N left» at the foot; and **the run of one screen at a time**, which starts with the highlighted ones, full screen on the
phone, with the whole capture, the screen's title and its context, the `duda` under «To look
at closely» when it carries one, and «Approve» / «Reject». **The before and the after always sit in the same place**, with «Before |
After» choosing which one shows: going from one to the other shows the change with everything
else still. How you get there —the tap or the address— is under «See details», and every capture
opens in a viewer that puts it at 100%, because the detail being approved is in the smallest
print.

## Manual steps — the type that was retired

(the owner, 2026-10-19: «they are not coding, they don't need a plan… many times they need a HITL»; retired on 2026-11-05)

**The manual step (`gestion`) was the piece for what a person does by hand so the work can carry
on** —creating a key in production, Merch loading their synonyms, the client making a call—, in
the hands of a person responsible. **It was retired as a type on 2026-11-05**: opening one
(`$API -p <project> gestion <area> …`) and turning a plan into one (`a-gestion <plan id>`) get
400 `tipoRetirado`, and the message says what is written instead. **What holds a plan back is
written as its BLOCKER**: an analysis that explains what holds it and its context, named in the
plan's `bloqueadoPor` (§Plans, `bloqueadoPor`).

**The manual steps that already exist stay alive**: they are read (`item gestiones <id>`,
`abiertos gestiones`), moved and corrected, and the goal's map paints them in their person
responsible's colour with their name on the corner; the map's door keeps asking for the open
one to be named.

```bash
$API -p <project> mover gestiones <id> <<< '{"estado":"pedida","nota":"message sent on Slack"}'   # the person responsible has it
$API -p <project> mover gestiones <id> <<< '{"estado":"hecha","nota":"searching Dolomites returns the Südtirol trips"}'
$API -p <project> mover gestiones <id> <<< '{"estado":"descartada","nota":"why it is no longer needed"}'
$API -p <project> corregir gestiones <id> <<< '{"responsable":"fran"}'   # into other hands of the project's list
$API -p <project> abiertos gestiones          # what is waiting on hands, across areas
```

The body of an existing manual step carries two sections, «What's needed» and «How we check»,
and its `responsable` is one of the project's. Their desks are `por-hacer` and `pedida`, and one closes **`hecha`**, with the note of how it was
checked, or **`descartada`**, with its why; both take their `nota` (400 `cierreSinNota`). The
owner closes it from its page too, with **Done** and **Drop**.

## Verifications — what gets looked at after delivery

**A plan is work delivered now; what happens with time is a verification of its area**: a
campaign read seven days after launch, the weekly retro of the reports sent, an account's first
month on air. It is born in the area of its topic with the day it is looked at from (`desde`),
and no goal counts it: the goal is achieved with its plans signed off, and the verification is
looked at the day it arrives. `contexto` brings, in `verificaciones`, the pending ones whose day
has arrived, so the session that starts sees them without remembering: it looks at each one as
its «How we look» says, closes it with what it saw, and what it saw, when it asks for work,
opens its plan.

```bash
$API -p <project> verificacion <area> <<'JSON'
{"titulo":"The first read of the new campaign","queEs":"The cost per chat of each ad seven days after launch","desde":"2026-12-09",
 "cuerpo":{"en":"# What we look at\n…\n\n# How we look\n…"}}
JSON
$API -p <project> contexto | jq '.verificaciones'                        # the ones whose day arrived
$API -p <project> mover verificaciones <id> <<< '{"estado":"hecha","nota":"what was seen"}'
$API -p <project> corregir verificaciones <id> <<< '{"desde":"2026-12-16"}'   # the day moves on
```

## Requests — what a bot asks to have built

**A request is what one of the owner's bots asks to have built to do its job**, signed
`bot:<slug>` (`proyecto.bots` in `contexto` says who each active one is; a retired bot's card is
read by its slug, with `$API -p <project> bots <slug>` or `GET /api/bots/<slug>`, and carries its
`retirado`). It is born `abierta` in the
area of its topic, with «What's asked» and «Why». The session that plans its work **takes it**:
the move to `tomada` carries `tomadaPor`, the id of the plan or goal of the project that handles
it (without it, 400 `solicitudSinQuienLaTome`; with an id that is neither, 404
`tomadaPorInexistente`). The session that signs that plan off moves it to **`hecha`** with what
was done, and one that stops applying is **`descartada`** with its why; both take their `nota`
(400 `cierreSinNota`). **`hecha` also needs `tomadaPor`**: the plan or goal that handled it is the
trail the bot follows on its ask. A taken request already carries it; one never taken names it in
the same move (without it, 400 `solicitudSinQuienLaTome`).

**Reopening it drops whoever had it**: the move to `abierta` removes `tomadaPor`, and the note of
that move in its history names the plan or goal that had it, with its title and id. Taking it again
names `tomadaPor` once more. An `abierta` request carries no `tomadaPor`: creating it open or
patching it while it stays open with that field answers 400 `tomadaPorSinTomarla`, and the field
goes with the move to `tomada`.

```bash
$API -p <project> abiertos solicitudes                                   # the open and the taken ones, across areas
$API -p <project> mover solicitudes <id> <<< '{"estado":"tomada","tomadaPor":"<plan or goal id>"}'
$API -p <project> mover solicitudes <id> <<< '{"estado":"hecha","nota":"what was done"}'   # a taken one; otherwise add "tomadaPor"
$API -p <project> mover solicitudes <id> <<< '{"estado":"abierta","nota":"why it comes back"}'  # drops its tomadaPor; the history keeps who had it
$API -p <project> item solicitudes <id> | jq '{estado, tomadaPor}'       # tomadaPor: {id, tipo, titulo, estado, enlace}
```

## The Goal — what several pieces pursue together

Work that takes several PRs —the back end, the web and the app of one feature; an index
built in stages; a migration in parts— is split into small plans, each in the area of its
world. **The goal is the general plan of that work, split into stages, and it is made of
plans that can be built**: a project piece, with no place, that says what we're after and what
is built at the end, and that each plan, bug or analysis names as its own. **It is achieved
once no plan is active**: what gets looked at after delivery, with use or with time, is a
verification of its area (§Verifications), and the goal closes without waiting for it. Its
page shows **its standing and its progress** at the top —how it is going in one word
with its percentage, the stage it is in and how many of its plans, bugs and manual steps are
done, with its bar— and under the body its path: what holds it back, the
timeline of its stages with each piece at its current desk, and **«Material»** with the rest
that names it, from any area (§The Goal).

**What holds back a plan of the goal is written as its blocker** (§Plans, `bloqueadoPor`): a
person who has to do something by hand, a key in production, the client's call. The analysis
that explains what holds it and its context is written first, and the plan names it in its
`bloqueadoPor` field. The manual step, the type that covered that case, was retired on
2026-11-05: the ones that exist still count in the progress like a plan —the requested one is
under way and the done one, ready— and the map still paints them.

**A goal is written for whoever reads it, and that can be the client once it is shared**:
each part in the words of whoever asks for it, while what ordered the work —the tickets, the
branches, each plan's sources— goes in its plan's Context. **Its door takes three sections
when it opens**, as headings of the body, all three with no code and within the ceiling of a
plan's «What changes»:

- **What we're after**: what will exist once it's achieved, as whoever uses the system sees
  it, in two to four sentences.
- **Why**: what whoever asks for it needs, in their words —a short quote when there is one—,
  in two or three sentences, and the link to the piece that develops it, an analysis or a
  decision.
- **When it's achieved**: one or two sentences with what is built and running once its last
  plan is signed off, in the client's words; it says how we know —a screen, a journey, a
  figure—, without repeating «What we're after» or listing ticket states. It is what the
  session signing off its last plan reads against what was signed, and its signed-off plans
  fulfil it. What happens with time —a campaign read seven days after launch, a weekly retro,
  an account's first month— is a verification of the area of its topic, with its date (§Verifications).

The 400 `aperturaIncompleta` names them with what each one states, and the one that brings
code or goes over its ceiling answers `seccionConCodigo` or `seccionLarga`, naming it. **The
patch that rewrites one charges it too** —`corregir objetivos <id>` with the whole body—, and
the one that comes back as it was goes through: what is already written reads as it is until
someone rewrites it, and the patch that only reorders «The map» at sign-off goes through
clean.

**Its path: «The map» is written, and the house paints today's state on it.** **The map**
is one more section of its body, after «When it's achieved» and at the same heading level:
the order of its plans by stage, which is judgement, with what is done and what is moving
painted on it, so it is the whole goal at a glance. A body written with the earlier name,
`# What's next` or `# Lo que sigue`, is read, charged and painted as «The map». Its shape
is a `d2` drawing of stages —it opens with `direction: down` and, on the next line,
`grid-columns: 1`, so each stage is a row and the map grows downward as stages are added; one
lane per stage, one box per plan saying what it changes and carrying `link:` to its plan, arrows
are dependencies—, then per stage a bold line with the stage and its
checklist, one item per plan that names the goal, `- [ ] [Plan title](link) — moves when …`,
the closed ones included, and one or two sentences on why that order, within 300 visible
characters without the drawing or the checklist items. **Each stage's name says what it
brings to whoever uses the system**, in their words, after its number —`**Stage 1 · Today's
catalogue**`—, because the house already says which one is done and which one is now; why
that order goes in its row's note or in the text before the first stage. **Each row's note
speaks to whoever reads the page**, the client too once the goal is shared: what that plan
waits on, in everyday words. Branches, rebases, PRs and ticket keys stay in the plan.

**When the page is served, the house paints today's state on both**, and says it with colour:
**done** in green with its ✓, **under way** in amber —commissioned, in progress, delivered—,
and **pending** on the paper with its grey outline. The drawing goes on top, at the column's
width, with each box filled by its plan's state, the current lane highlighted and the lane
with everything done carrying its ✓. The checklist is drawn underneath as a vertical
timeline: the done stage folded with its ✓, the current one open under «Now», the next ones in
soft ink, and «No stage» closing the line with the plans, bugs and manual steps that pursue the
goal and no stage names. Each box and each row of a plan opens its card —its title and its «What
changes»—, and the card's title leads to the plan. The page header opens with its standing
—«In progress 40%», the word in its state's colour— and says «Stage N of M · X of Y done» with
its segmented bar in the same colours, counted over what pursues the goal —a piece a stage names
without pursuing it is painted in its stage, outside the count—, and each piece its reader sees
turn done gets a small celebration once. **A manual step is painted in its person
responsible's colour**: its box is written like a plan's, with `link:` to the step's `enlace`,
and the house fills it with the pale of that person's colour and an ink outline, with a
narrator's box on its top corner —the hand-drawn frame in the full colour— holding their name,
or «Your turn» to whoever has their email; one no longer on the list reads by its slug, in
grey. Plans keep their state's colour, so what a person does by hand stands out at a glance,
and a done step is painted done, with its ✓, and keeps the name on its corner. **A blocked plan is painted in a soft red**: its box carries the label «Bloqueado» on its
corner, which leads to the analysis that explains the blocker, its row in the line by stages goes
soft red with «Blocked by <analysis title>» linked, and its page opens with a soft red strip that
links the same analysis; `{"bloqueadoPor":null}` takes the red away. **A plan waiting
on an open manual step that already exists says so at the foot of its box** (§Plans, `dependeDe`): a monospace line
in the colour of that step's person —«WAITS ON A MANUAL STEP OF YOURS» to whoever has it,
«WAITS ON A MANUAL STEP BY MERCH» to everyone else—, naming the reader's own when one is
theirs, and the first open one otherwise; it goes once the step is done. The arrow from the
step to the plan is written in the map, like every dependency. A section that does not read as
stages is painted as its markdown, with its drawing painted.

**The patch charges it** (`$API -p <project> corregir objetivos <id>`, with the whole
body) while the goal is open and has open plans or manual steps that name it, once the project
closes its `caminos` adaptation or once the body already brings the heading: missing or empty
answers 400 `caminoIncompleto` with its outline, without a drawing `seccionSinDibujo`, too long
`seccionLarga`, and an open plan or manual step the checklist does not name by its link
`planesSinNombrar`, with the items ready to paste, and one that no box of the drawing links
with its `link:` `planesSinCaja`, with the box ready to paste in its stage's lane, and `mapaAncho` when the
compiled drawing is wider than the paper allows with its lettering still legible: the body is
reordered into one-column stages (`grid-columns: 1`) and sent again. **The map names every open plan and every
open manual step**: a step in `por-hacer` or `pedida` goes in its stage, next to the plans it
unblocks, and a done one leaves the count like a done plan. Any other goal carries the section
free, within 600; its opening takes only the three sections, because it is born before its
plans.

**«In flight» and «Waiting on others» are derived when read** from the pieces that name
the goal, so they are always current: in flight, its plans in `encargado`, `en-curso` or
`entregado`, each with its desk, the front that holds it and the roles it waits on; waiting
on others, first the open decisions that name it, with who decides and what they block, then
the open consultations, client questions and visual checks still before their answer, then
every goal in its `dependeDe` that still holds it back —open or dropped—, with its progress,
in the list's order, then every live request of its plans with its role and what it needs,
linked to `…#pedido-N`. The goal's page reads from the visual to the hardest to read: the
header with its progress —and the «Achieved» band with its date once closed—, the «Waits on»
strip with one row per thing waiting on others, «The map» with its drawing and the
timeline —where a plan in flight carries its front—, then the body in a fixed order whatever
order it was written in —«What we're after», «When it's achieved» and «Why», each under its
own heading, and any section the author added after them—, «Unblocks», «Material» with what the
line does not hold, and the closing, its history and its book at the foot. Its read brings
the path in `camino` —`enVuelo`, `espera` with each row's `clase` (`decision`, `pieza`,
`objetivo` with its `avance`, `pedido`), and `sinNombrar` with the open plans and manual steps its
«What's next» does not name yet, while it charges its order—. What the path closed is told by the
goal's book, and the public mirror serves the header, the body, the line and «Material», in
the single language of its publication.

**It opens in the project**: `$API -p <project> objetivo`, with no area (`POST /api/objetivos`),
and it takes its number and its slug in the project. An area that a session on the previous
client still names becomes its first area when it is a live one, and the response says so in
its `aviso`. The
pieces that pursue it live in their areas; the patch turns down the place gestures on a goal
—`hilo` and `tambienEn`— with 400 `sinLugar`.

```bash
$API -p <project> objetivo <<'JSON'
{"titulo":"…","queEs":"what the back end, the web and the app pursue together","prioridad":"alta",
 "areas":["<area>","<area>"],
 "cuerpo":{"en":"# What we're after\n…\n\n# Why\n…\n\n# When it's achieved\n…"}}
JSON
# → answers the goal's id: it is what each piece names

$API -p <project> plan <area> <<'JSON'
{"titulo":"…","queEs":"…","cierraEn":"the PR that brings it","objetivo":"<goal id>","visual":"ninguna","modelo":"opus","esfuerzo":"high","cuerpo":{"en":"<the nine sections of the handoff: # What changes · # Source · # Task · # The idea · # Destination · # Context · # Pattern to follow · # Scope · # Out of scope>"}}
JSON
$API -p <project> corregir planes <id> <<< '{"objetivo":"<goal id>"}'   # a piece already open joins it
$API -p <project> corregir planes <id> <<< '{"objetivo":null}'          # and leaves it
$API -p <project> corregir <decision id> <<< '{"objetivo":"<goal id>"}' # a decision, through its own door

$API -p <project> item objetivos <id>     # the goal with its `piezas`, its `avance` and its `camino`
$API -p <project> corregir objetivos <id> <<'JSON'   # orders its plans: the whole body goes
{"cuerpo":{"en":"# What we're after\n…\n\n# Why\n…\n\n# When it's achieved\n…\n\n# The map\n…"}}
JSON
$API -p <project> abiertos objetivos      # what is pursued today in the project
$API -p <project> mover objetivos <id> <<< '{"estado":"logrado","nota":"what was achieved"}'
$API -p <project> mover objetivos <id> <<< '{"estado":"descartado","nota":"why it is no longer pursued"}'
```

**A goal carries a priority, in the plan's words**: `alta` · `media` · `baja` · `algun-dia`,
and `media` when it declares none. It is the order the open goals are read in —the menu's
block and the phone's Goals axis, with an arrow on the one that moves away from `media`—, and
whoever plans decides it: it goes in the JSON at opening and changes at any desk with
`corregir objetivos <id>`, or from the header of its page. An open `algun-dia` goal waits for
its moment at the foot of the open ones. The read always serves it, with `media` when none was
declared.

```bash
$API -p <project> corregir objetivos <id> <<< '{"prioridad":"alta"}'        # moves it to the front of the open ones
$API -p <project> corregir objetivos <id> <<< '{"prioridad":"algun-dia"}'   # leaves it at the foot, waiting for its moment
```

**Every piece takes the `objetivo` field**, when opened or through `corregir`: the id of an
**open** goal of the same project. The door checks it the way a
visual check checks its plan: an id that does not exist answers 404 `objetivoInexistente`,
one that is `logrado` or `descartado` answers 400 `objetivoCerrado`, and **a goal does not
name another one** —there is a single level—: 400 `objetivoAnidado`, which says where the
order between goals goes: in `dependeDe`. `{"objetivo":null}` removes it. **Naming a published
goal puts the piece outside in the same act**, under the goal's password and in its language
—a decision stays inside—: before writing the field on a piece whose goal is published, read it
as something whoever holds that link will read. **You write the id and read the address**: the piece's read brings it resolved,
`"objetivo":{"id":"…","titulo":"…","enlace":"https://…"}`.

**A goal that comes after another declares it in `dependeDe`**: the list of ids of the goals
that have to be achieved first, in the order they are waited on. It is a relation between
sibling goals —a piece's `objetivo` still says what it pursues—, the goal that waits declares
it, and the other side is derived on read. It goes in when the goal opens, in the JSON of
`$API -p <project> objetivo`, or with `corregir objetivos <id>`: the list arrives whole and
replaces the previous one, with each id once, and `[]` removes it. The door charges three
rules: 400 `dependeDeSiMismo` when the list holds its own id, 404 `dependenciaInexistente`
with every id that is not a goal of the project, and 400 `dependenciaCircular` when the list
closes a cycle, named by its titles —«A» waits on «B», which waits on «A»—.

```bash
$API -p <project> objetivo <<'JSON'
{"titulo":"…","queEs":"…","dependeDe":["<id of the goal achieved first>"],
 "cuerpo":{"en":"# What we're after\n…\n\n# Why\n…\n\n# When it's achieved\n…"}}
JSON
$API -p <project> corregir objetivos <id> <<< '{"dependeDe":["<id>","<id>"]}'   # the whole list, in its order
$API -p <project> corregir objetivos <id> <<< '{"dependeDe":[]}'                # and removes it
$API -p <project> item objetivos <id> | jq '{dependeDe, destraba}'
```

**A goal is born naming the areas it changes, in `areas`**. Every goal changes one or more
worlds, and each area's snapshot tells what its world is: **before opening it, read the
snapshot of every area it touches** (`$API -p <project> estado <area>`), and declare them when it
opens. The field names worlds —the `objetivos` collection and the `objetivos` adaptation are
other things—: each name is the slug of a live area, or of one of its sub-areas, which leads
to its area. The list arrives whole and replaces the previous one through `corregir objetivos
<id>`, each area once and in its order, and `[]` removes it. A name that is not an area of the
project answers 404 `areaInexistente` with the areas there are, and `compartida` or Nice To
Have answer 400 `areaRetirada`. The read serves `areas` with the declared ones first and then
the areas of the places its pieces are seen from, each once and only the live ones, each with
its `nombre`, its link and its current snapshot —`numero`, `fecha`, `hito` and `delObjetivo`,
whether that snapshot carries this goal as its milestone—; an area with no snapshot yet travels
without `foto`. Its page lists them inside, in «The areas it touches».

**Once achieved, the response names the areas waiting for their definition**, in
`areasPorRenovar`: every area of the goal whose current snapshot does not carry it as its
milestone yet, with its `area`, its `nombre`, its `foto` when it has one and the `comando` that
takes the new one, `bitacora-api escribir-estado <area>`. The session that achieves it runs
each `comando` with `-p <project>` and the snapshot's body on stdin —its sections in `cuerpo`,
its `hito`, `"objetivo":"<id>"` as its milestone and the compiled `diagramas`—, with its
`# What changed` while the project has not closed `definicion`; Harness stays out, because its snapshot belongs to the owner, and the field
is missing when none waits.

```bash
$API -p <project> mover objetivos <id> <<< '{"estado":"logrado","nota":"what was achieved"}' | jq -r '.areasPorRenovar[]? | .area'
$API -p <project> escribir-estado <area> < snapshot.json   # {"escritoEn":"en","cuerpo":{"en":"# What it is\n…\n\n# The map\n…\n\n# What changed\n…"},"hito":{"en":"…"},"objetivo":"<id>","diagramas":[…]}
$API -p <project> corregir objetivos <id> <<< '{"areas":["<area>","<area>"]}'   # the whole list, in its order
$API -p <project> corregir objetivos <id> <<< '{"areas":[]}'                    # and removes it
$API -p <project> item objetivos <id> | jq '.areas'
```

**A goal that produced a piece —an ad, a reel, an image— declares it in the same `mover` that
achieves it**: its `ficha` names `portada`, the path of a project attachment with a png, jpg,
jpeg, webp, gif or avif extension; `medio`, one with mp4, mov, webm or m4v, or mp3, wav, m4a,
aac, ogg or flac; and `marca`, free text; the kind of piece is the run that produced it, in
`flujos`, which replaces the goal's list: it carries the runs the goal already had plus the
piece's. Each path is the one `capturar` returned, or the `rutaOrigen` that `adjuntos <place>`
lists, without `/adjunto/`. **`capturar` uploads the file straight to storage, whole**: it asks
the logbook for a signed write address, sends the file there and confirms the upload, which is
what registers it, so the final video goes up at full quality. The request carries the file's
size, and one over storage's ceiling is refused there, before any byte travels, with a 400
giving its size and the ceiling. An upload that breaks off leaves the file unregistered:
running the same command again uploads and registers it. A confirmation that gets no answer
from the server is repeated once on its own —the same confirmation, which leaves a single
record even when it arrives twice—, and the server's first answer stops it. If the repeat gets
no answer either, the file is in storage and whether it was registered is unknown: running the
same command again answers 409 `adjuntoTomado` when the record went in, and otherwise uploads
and registers it; `capturar --reemplazar` uploads and registers it either way. The server
checks that each attachment exists and carries the extension of its key —400 `piezaInvalida` names each key and its path—, a key set to `null`
leaves the ficha, and the achieved goal's page shows the piece under its «Achieved» band.
**Achieved without a cover, the response brings `portadaFalta`** when one of its `areas`
already has a gallery —another achieved goal tagging it declares its own—:
`{"areas":[{"area","nombre"}],"comando":"…"}`, with the `corregir` that declares the piece. The
session runs it on the spot, naming the cover and the medium of what it delivered; the field is
missing when no area asks for it.

```bash
$API -p <project> adjuntos <place> | jq -r '.[].rutaOrigen'   # the paths of the piece's cover and medium
$API -p <project> mover objetivos <id> <<'JSON' | jq '{areasPorRenovar, portadaFalta}'
{"estado":"logrado","nota":"what was achieved",
 "ficha":{"portada":"pieces/web-ad-hook-a.jpg","medio":"pieces/web-ad-hook-a-review.mp4","marca":"<brand>"},
 "flujos":["<run that produced it>"]}
JSON
$API -p <project> corregir objetivos <id> <<< '{"ficha":{"portada":"pieces/intro-greeting.jpg"}}'   # the cover portadaFalta asked for
```

**The dependency orders and warns**: the plans of a goal that waits are commissioned all the
same, and what changes is what its page and its read tell. The awaited goal **holds it back**
while it is open or dropped —a dropped one shows as dropped and holds it back until someone
removes the dependency or changes it—, and once achieved it unblocks it. The goal's page says
on top **Waits on**, with every awaited goal and its progress —or its desk once closed—, and
**Unblocks**, with the goals waiting on it: open ones first, then achieved ones, without the
dropped. Every name leads to its page, and the page names the goals its reader opens: a
guest reads the ones seen from their lines or from a piece they see, in «Waiting on others»
too. The read brings them in `dependeDe`, in its order, and `destraba`, each
`{"id","titulo","estado","enlace"}`; an id that no longer exists travels with its id alone,
and each field travels when it has something.

**The goal reads at its project address, `/<project>/objetivo/<id>`**, which is the one its
`enlace` in the API, its menu row and the **Pursues** line of every piece carry. A goal born
in an area keeps its address from then, `/<project>/linea/<area>/<slug>`, and that address
leads there, so the links already going around keep working. Whoever sees the whole project
opens it, and a guest does when they see any of the pieces that pursue it: whoever works on a
piece reads where it is heading.

**A decision made along the way names it through its own door**, with the same check:
`"objetivo"` goes in the JSON of `$API -p <project> decision <area>` next to its frame, and
`corregir <id>` —without the type— adds or removes it. It shows in «Material» with its row,
which leads to its point, and the progress leaves it uncounted:

```bash
$API -p <project> decision <area> <<'JSON'
{"titulo":"…","veredicto":"…","bloquea":"…",
 "opciones":[{"titulo":"…","implica":"…"},{"titulo":"…","implica":"…"}],
 "recomiendo":0,"recomendacion":"…","cierraEn":"…","cuerpo":"…","objetivo":"<goal id>"}
JSON
```

**The page of every piece opened through its type says on top what it pursues**: the
**Pursues** line, with the link to the goal's page, which opens by the same rule: whoever
reads the piece opens the goal it pursues. In the public mirror the link leads to the goal's
published address, and an unpublished goal reads by its name alone.

**The goal belongs to the project, and reads that way.** The menu has its own block, **«The
goals»**, at the very top: every goal its reader opens is a row that opens its page, where its
pieces are walked through. Open goals come first, by their priority —high, medium, low and
someday— and within each from the most recent activity —its own or its pieces'— to the oldest,
and achieved ones after them, dimmed; a dropped one leaves. At the foot, whoever sees the whole
project gets **«No goal»**, with the live pieces that pursue none and each one's place in the
margin, except the bugs, which read in their area, and the analyses, which read in «The
analyses». Under each one's name goes **the bar of its standing**, filled up to its percentage,
with the figure and the state in one word. The phone's Goals axis orders them the same way and
carries the same bar in each group's head. The by-type axis (`/<project>/tipo/objetivos`) lists
them in a single batch, the project's, and the project's timeline says «Goal» in the margin of
its moves.

**Inside each area, the goal heads the place's pieces that pursue it**, with the glyph of its
desk and in the order of the work, and the group sits where its most advanced piece sits: the
plan in progress stays on top. An achieved one keeps grouping, dimmed, and a guest reads the
group of every piece they see, because seeing a piece opens its goal; a dropped one, and in
the public mirror one that is not published, leave their pieces loose, like whatever pursues
none. **`subarea <place>` lists the place's pieces with the
resolved `objetivo` on every row**, so a session reads the same grouping, and **`tablero`
brings the goals in their own list**, `objetivos`, each with its `id`, `titulo`, `queEs`,
`estado`, `prioridad`, `marcha` and `url`, and its `dependeDe` and `destraba` when it has
them:

```bash
$API -p <project> subarea <place> | jq '[.items[][] | select(.objetivo) | {titulo, objetivo: .objetivo.titulo}]'
$API -p <project> tablero | jq '.objetivos[] | {id, titulo, estado, prioridad, marcha, dependeDe, destraba}'
```

**An entry names it too**: `"objetivo"` in the JSON of `$API -p <project> entrada <area>`,
and `corregir-entrada <area> <id>` adds or removes it, with the same check. That way what was
noted along the way —the meeting, the delivery, the incident— enters **its book**, next to
what settled among the pieces that pursue it: `$API -p <project> libro objetivo <id>`, and on
its page the link at its foot.

```bash
$API -p <project> entrada <area> <<'JSON'
{"tipo":"entrega","titulo":"…","cuerpo":"…","objetivo":"<goal id>"}
JSON
$API -p <project> corregir-entrada <area> <entry id> <<< '{"objetivo":"<goal id>"}'   # an entry already written joins it
$API -p <project> corregir-entrada <area> <entry id> <<< '{"objetivo":null}'          # and leaves it
```

**The goal's read brings what pursues it**, derived on read: `piezas` —each with its `tipo`,
`titulo`, `estado`, `hilo`, `area` and `enlace`— and `avance`, which counts the work:

```json
{"avance":{"total":5,"cerradas":2,"abiertas":3,"enCurso":["<id of the plan in progress>"]}}
```

The progress counts plans, bugs and manual steps: `cerradas` is what is done or fixed,
`abiertas` the rest, and `enCurso` names the plans a session has in hand. What is dropped leaves the count;
an analysis, a consultation or a decision is listed without counting.

**And `marcha` says it at a glance**, with the same number as the menu and its page:

```json
{"marcha":{"estado":"en-curso","hechas":2,"total":5,"porcentaje":40}}
```

The `porcentaje` is what is done over the total, rounded down. The `estado` follows this
precedence: `logrado`, its desk; `espera`, when a goal in its `dependeDe` still holds it back
—open or dropped—; `por-cerrar`, with everything done and the goal open: the signal to close it
with its note; `en-curso`, with a piece commissioned, in progress or delivered, or with one done
and another pending; and `sin-empezar`. A dropped goal brings `marcha` as `null`.

The page lists and counts what
the reader can see: on the public mirror, the published goal opens every piece that pursues it,
under the goal's password and in the language the owner chose when publishing it —a decision
stays inside—; a guest, the ones seen from the lines shared with them.

**Closing it takes its `nota`**: calling it achieved is a judgement, and so is no longer
pursuing it. `mover objetivos <id>` to `logrado` or `descartado` without a `nota` answers 400
`cierreSinNota`; reopening it goes through clean. **The session that signs off its last open
plan calls it achieved**: it reads «When it's achieved» against what was signed off, closes
the goal with a note on what was achieved when the condition holds and tells the person in
one line, which names every open goal it unblocked (its `destraba`), and when something is
missing, that is the next plan. Dropping a goal is the
person's call. The person closes it from the goal's page
too, with **Achieved** and **No longer pursued**, each with its line.

**The door enforces the definition when the goal is achieved**, through the API and from the
page: a piece under way —a plan commissioned, in progress or delivered, a requested manual
step, an idea or a script in progress— holds the closing back with 400 `trabajoActivo`, which
names each one; it gets signed off, dropped or moved to another goal, and the goal is achieved
after that. **Pending plans, the ones never dispatched, are dropped with the closing**, each
with the achievement's note, and the answer names them in `descartados` (each with its `id`
and its `titulo`); an open bug stays open in its area, and a plan with a creative deliverable
moves through its own review.

**An area the project opened to gather the plans of one initiative becomes a goal** of the
project, through the `objetivos` adaptation, which the owner runs: the goal opens in the
project, every piece of the area names it —one that already pursues another goal keeps it—,
each place merges into the area of its world with its old slug as an alias, and the area is
retired. The old addresses keep leading to the pieces, which now read under their goal.

## Planning — the same gesture in every project

**Every piece of planning ends as a logbook plan, in its area.** The method is one and it
lives here: whichever project you plan in, planning is this same gesture through the same
doors.

**Its area is settled first.** List the areas (`$API areas`) and ask the user which one the
plan joins — the plan is theirs, and so is the area it belongs to. What is good but not a
priority yet goes to the area of its topic with `"prioridad":"algun-dia"`; when the topic is a world no area holds, open its
area (`$API abrir-area`) and say so in your report.

**The plan comes out of what was already discussed.** A title that names the topic in
everyday words, with the conclusion in `queEs` and in the body; a `cierraEn` saying where
it closes — the door demands it: without a close there is no plan —; a `modelo` and an
`esfuerzo` saying what it is built with, which the door demands too (see *Plans* above); and a
body carrying the reasoning the conversation produced. Write it with
`$API plan <area>` and finish the gesture by handing the user the `enlace` the response
returns — the item's full address — so they can keep reading it in the web app. **When the
topic takes several PRs, open its goal first** (`$API objetivo`, in the project, §The Goal) and each
plan names it when opened, with `"objetivo":"<id>"`. The
tie-break between types is the standing one
(see *Plans* above): understanding left asks for an analysis, executing asks for a plan,
choosing between exclusive paths asks for a decision.

**Claude Code's plan mode (`/plan`, shift+tab) is the harness's working mode** for
thinking a change through before touching it; the plan it produces is recorded through
this same gesture — what was thought out lives in its area and outlives the session.

```bash
$API -p <project> areas          # where it goes: the project's areas — ask BEFORE writing
$API -p <project> objetivo <<'JSON'   # when the topic takes several PRs: what they pursue together, in the project
{"titulo":"…","queEs":"…","cuerpo":{"en":"# What we're after\n…\n\n# Why\n…\n\n# When it's achieved\n…"}}
JSON
$API -p <project> plan <area> <<'JSON'
{"titulo":"…","cierraEn":"the PR that brings it","objetivo":"<goal id, when it pursues one>",
 "queEs":"…","visual":"ninguna","modelo":"opus","esfuerzo":"high",
 "cuerpo":{"en":"<the nine sections of the handoff: # What changes · # Source · # Task · # The idea · # Destination · # Context · # Pattern to follow · # Scope · # Out of scope>"}}
JSON
```

## What is someone else's

- **Supersede, never edit.** When your work makes an existing entry obsolete, mark it
  (`$API superar <place> <entry-id>` with `{"superadaPor":"…"}`) and write the new one.
  The record stays whole; the mark says history.
- **Deleting is the owner's.** Your key can't delete anything — if something should
  never have existed (a duplicate, an area opened by mistake), tell the owner.
- **The hours panel is the owner's.** It belongs to their client relationship and your
  key doesn't reach it.

## The project's system — read before deciding

`$API contexto` returns everything that describes how this project works: the
**domain** (`dominio`: what the client makes a living from, in THEIR words — what they
do, what they sell, to whom, and what sets them apart), the **glossary** (what each word
means HERE, and whose voice it is — the client's vocabulary wins), the **stack** (each
piece with its responsibility, its level and what it is built with), and the **flows**
(end-to-end journeys, step by step, the project's integration tests), the **sources**
(`fuentes`: what the client handed over, with how old each thing is and which one rules),
the **people responsible** for the manual steps (`proyecto.responsables`, each with their colour),
the owner's active **bots** (`proyecto.bots`, each with its `slug`, its `nombre` and what it does
in `queHace`: a piece signed `bot:<slug>` was written by that bot of the project; a retired bot's
card is read by its slug, with `$API -p <project> bots <slug>` or `GET /api/bots/<slug>`, and
carries its `retirado`)
— plus the project's
**instructions** (`instrucciones`: how the job cycle runs here — where each session
stands, what gates a commit, how the PR goes out, how it is billed), as raw markdown
when the owner loaded them. They are project material: read them, and follow them
under the repo's own law. A decision taken
without reading it is taken blind.

**The domain and the glossary are two different things.** The domain is the BUSINESS; the
glossary is how each thing in it is named. Read the domain first: the stack reads
differently once you know which business it holds up.

When you work with a piece or a term that has no
entry yet, add it — `$API anotar-pieza`, `$API definir` — while it's in front of you.
A stack piece carries its `nivel` (`sistema` · `contenedor` · `componente` · `libreria`,
and `dentroDe` with the slug of the container it lives in — a library belongs inside the
service that uses it, not beside it), `tecnologia` (what it is built with: «Node · GraphQL
· Fargate»), `documentacion` (the URL of its official docs, shown as a
link on its card) and `notas` (the basics you need to work with it: version, plan,
account, the limit that bites) — fill them in when you have them at hand.

**A flow IS its steps.** Each one carries `que` (what happens, in a sentence anyone
understands without knowing how it is built — the only required field), `etapa` (the stage
that groups consecutive steps), `actor` (who triggers it), `pieza` (the stack slug that
acts), `area` (the area it passes through when the run leaves the flow's home) and `detalle`
(the technical detail, folded away). The sentence is for the client and
the detail is for whoever builds it; both in the same row is what keeps a journey from
having to pick one of the two readers. The flow's page opens its run with a map drawn from
those steps —one box per step carrying its sentence up to the first pause, grouped by stage
when the run is long—, so a `que` whose first clause names the step reads well in the map.
A flow that crosses areas is read from each of them: with `?area=<slug>` in its address, the
map opens that area's stretch step by step and folds each stretch of another area into one
dotted box with its colour dot —"comes from", "passes through", "continues in"— that leads to
the same flow seen from that area; the strip runs through that stretch's screens, and each
area under "passes through" in the header leads to that view.
Below the map come the flow's screens when it has them (`capturar-paso`): the strip of the
run with each step's screen in order, phone or desktop —a switch picks which when there are
both—, and each step with a screen shows it small beside its sentence; tapping one opens it
large, and the arrows move to the next step's screen.

Each step also carries its `id` —`p1`, `p2`…, the same in every language layer—, which the
bitácora sets when the step is born. `$API editar-flujo <slug>` replaces the whole run, so
**send each step with the `id` that `$API flujo <slug>` brings, and the new one without
it**: the id is what keeps a step's screen with it when another step is inserted in the
middle. A step without an id in another language layer takes the id of the original's step
in the same position. The original layer arriving with no id at all, in a flow that already
stores them, answers 400 `pasosSinId`, and an id the flow does not have, 400
`pasoDesconocido`. In another layer, the id a step takes by its position that another step
of that layer already carries answers 400 `pasoRepetido`: send that layer with each step
named by its id. And an edit that finds the run changed while it was being written —a
capture stored its steps' ids, or another edit rewrote it at that moment— answers 409
`flujoCambiado`: read the flow again and send the run over today's.

**A flow lives in an area and crosses the ones its steps name.** Its home (`area`) is the
area where it happens —the business owner's app, or the engine—, and a step that leaves it
names its own; a step without one passes through the home. The areas it crosses are derived
from its steps, and the flow reads from each of them. Name the home and each step's area by
the area's slug, the slug of one of its sub-areas or SEO's other name; a name that is not a
live area answers 404 `areaInexistente` with the ones there are, and a retired area, 400
`areaRetirada`. The step's area is read from the original layer, by the step's `id`.

```bash
$API flujos --area busqueda     # the flows that live in that area and the ones with a step passing through it
$API editar-flujo flujo-pagina-catalogo <<< '{"area":"engine"}'   # the flow's home
$API editar-flujo flujo-pagina-catalogo <<< '{"pasos":[{"id":"p1","que":"…"},{"id":"p2","que":"…","area":"busqueda"}]}'
$API editar-flujo flujo-pagina-catalogo '{"area":"engine"}'   # the JSON also enters as an argument
```

**The flow's reading comes back as it goes out**: the `pasos` that `$API flujo <slug>` serves
are edited and sent back as they are, and an optional text field set to `null` is taken as
absent.

`$API flujo <slug>` brings its home (`casa`) and the live areas it touches (`areas`, home
first), each with its name and link; the flow's page says in its header where it lives and
what it passes through, and a step that leaves the home names its area beside its sentence.

**And each step keeps its SCREEN**, one per device —`celular` and `escritorio`—: the current
capture of that moment of the run, with its date and what it was taken on. When you walk a
flow on the device —verifying a PR, or bringing the flow up to date—, leave the screen of
each step you passed, naming it by its id:

```bash
$API flujo read-a-plan | jq '.pasos[] | {id, que}'    # each step's id
$API capturar-paso read-a-plan p3 p3.png --dispositivo celular --sobre "PR #42"
# → {"flujo","paso","dispositivo","ruta":"flujos/read-a-plan/p3-celular-<date>.png","url","fecha","sobre"}
```

Every capture is stored under a new name in the flow's folder, so the previous one stays
saved and the new one becomes current. `$API flujo <slug>` brings the current ones in
`capturas`, by step id and by device, each with its `ruta`, `url`, `fecha`, `sobre` and
`autor`; `$API adjuntos --flujo <slug>` lists every capture of the flow, current and earlier,
each with its path. The screen is one in every language, so rewriting the steps' text leaves
it in place; removing a step from the original layer takes its capture with it. A step the
flow does not have answers 404 `pasoInexistente`, a file that is not an image, 400
`noEsImagen`, and a flow that an edit changed, or that was deleted, while the capture was
uploading, 409 `flujoCambiado`: the capture is not kept, and you run it again with the step
that `$API flujo <slug>` brings.

**Each screen says whether it is up to date.** It is **to renew** when a plan that names the
flow in its `flujos` was signed off (`hecho`), or a bug that names it was fixed (`arreglado`),
after the screen was taken: the run changed and the screen shows the old one. The plan the
screen came from keeps it up to date even when it is signed off later, because its after
captures already show its change: that is the `plan` that `capturar-paso --plan <id>` declares.
With that, each flow is **up to date** (every step has an up-to-date screen on some device),
**to renew** (some screen fell behind), **incomplete** (none fell behind and steps are missing)
or **without screens**. The strip, each step's thumbnail and the short strip on its row in the
area page carry the mark, and the QA area's page gathers it in "The coverage": one row per
flow in the project, the waiting ones on top. `$API flujos` brings each flow's `pantallas`, and
`$API cobertura` is QA's tray, the ones waiting, to renew first:

```bash
$API cobertura
# → [{"slug","nombre","url","pantallas":{"estado":"por-renovar","pasos":{"con":4,"de":6},
#     "cuenta":{"celular":{"con":4,"de":6}},"masVieja":"<date>",
#     "dejaronAtras":[{"tipo":"plan","id","titulo","url","fecha"}]}}, …]
$API capturar-paso read-a-plan p3 p3.png --dispositivo celular --sobre "PR #42" --plan <plan-id>
# --plan: the plan the screen comes from; an id the project does not have is 404 planInexistente
```

When you close the request of a plan with `visual: captura` that names flows, leave the after
captures as the screens of those flows' steps too, with `--plan <plan-id>`: its sign-off keeps
them up to date. `dejaronAtras` names each plan or bug that left a screen behind, with the date
it settled; that date carries `inferido` when the item does not keep the move that settled it
and its last write is taken instead.

### The people responsible — who does each manual step

A manual step is what a person does by hand so the work can carry on —creating a key in
production, Merch loading their synonyms, the client making a call—, and **each project
declares once who those people are, each with their colour**: their `slug` names them and their
`tinta` is the colour they are recognised by. `$API contexto` brings the list in
`proyecto.responsables`, each name in the language you asked for.

```bash
$API responsables      # the list as it is written: each name with its layers, its tinta and its email
```

| Field | What it carries |
|---|---|
| `slug` | How they are named: kebab-case, once in the list |
| `nombre` | How they read, by language |
| `tinta` | Their colour, one of the house four: `turquesa` · `violeta` · `rosa` · `ambar` |
| `email` | Optional: the account they sign in to the logbook with; with it they read «Your turn» on what is theirs |

The list belongs to the owner, who writes it whole with `$API escribir-responsables`; `$API responsables` only reads it. **A manual step in the hands of someone
the list does not have waits for them to be on it** (§Manual steps): ask the owner to add them
—their slug, their name and a colour that sets them apart from the ones there— and open the
step naming that slug once they are.

### The sources — what the client handed over, and which one rules

A **source** is what came from outside: a sheet the client keeps editing, a PDF, a Slack
channel, a Figma file, a board. It is registered once at PROJECT level and its `tags` make it
show up in every area it names — one channel talks about search, the CMS and the
infrastructure in the same week, so hanging it off a single area hides it from the other
two.

What the card has to be enough for is **judging the material WITHOUT opening it**: which side
it comes from, how old it is, whether whoever produced it keeps editing it, and whether our
copy is current. Those four decide whether what it says still holds.

| Field | What it carries |
|---|---|
| `nombre` · `queEs` | What it is called and what it answers, in one sentence. Bilingual, like every card; `queEs` is left out when the material arrived with its name as its whole card |
| `clase` | What kind of thing it is: `documento` · `hoja` · `canal` · `tablero` · `diseno` · `pagina` |
| `procedencia` | Where it is read from: `google-sheets` · `google-docs` · `slack` · `jira` · `figma` · `miro` · `email` · `drive` · `mano` · `bitacora` (an owner's analysis taken to Sources) |
| `producidaPor` · `lado` | Who wrote it, and which side it is on: `cliente` · `equipo` · `nuestro` · `proveedor` · `dueno` (the project owner's word: an analysis of theirs taken to Sources, which reads right after the client's live source) |
| `fecha` | **The source's own date** (`AAAA-MM-DD`): when its author produced or sent it — not when you recorded it |
| `vigencia` | `viva` while its author keeps editing it; `fechada` when it is a snapshot of one moment |
| `superadaPor` | The slug of the one that replaced it: it gets marked and stays, like a glossary word |
| `url` · `ref` | Where it lives outside, and the handle it is refreshed by (the doc id, the channel id, `fileKey/nodeId`) |
| `espejo` | Our copy: its attachment, when it was taken, and the fingerprint of its content |
| `tags` | Free slugs — areas, stack pieces, words: this is what makes it appear in each area |
| `nota` | What you need to know to use it: the quota, the sharing permission, the sheet that matters |

**Which one rules is DERIVED from the order**, so it cannot go stale: the client's live one
goes first, then the owner's, then the other live ones, the dated ones newest first, and a
superseded one says so, dimmed at the foot. Each voice rules in its own ground: the client in
what is wanted, the vendor in what its tool does, and the owner in what gets done. No field declares precedence — it comes out of vigencia, side and date.

**Each source keeps its reading**: the curated copy —what it says as of its copy, what changed
since the previous reading, and what clashes—, sealed with the copy that was read. The list
serves its headline with `lectura.vieja` when the copy changed afterwards, and
`$API lectura <slug>` brings it whole: read it instead of the raw copy. An owner's analysis
taken to Sources is read whole, with `$API item analisis <ref>`.

```bash
$API fuentes                    # the whole register, in that order
$API fuentes algolia            # the ones on a topic: the slug of an area or a stack piece
$API fuentes search,algolia     # several topics, comma-separated: one tag is enough for a source to show
$API fuentes "" hoja            # sheets only
$API fuente attribute-register  # one whole, with its mirror
$API por-sincronizar            # the live ones whose copy went stale, with their handle and fingerprint
```

**Before deciding anything on a topic, this answers what material exists and which one
rules** — which is why it travels inside `$API contexto`. A claim resting on a `nuestro`
source is a claim about our own draft, not about the domain: `lado` is what keeps that
distinction, the same one a glossary word's `voz` keeps.

```bash
$API anotar-fuente <<'JSON'
{"nombre":"The attribute spreadsheet",
 "queEs":"The register where the client sets the scope attribute by attribute: what gets tagged, which system it comes from, and its search configuration",
 "clase":"hoja","procedencia":"google-sheets","producidaPor":"Fran McCann","lado":"cliente",
 "fecha":"2026-09-08","vigencia":"viva",
 "url":"https://docs.google.com/spreadsheets/d/1Qc.../edit","ref":"1Qc...",
 "tags":["algolia","modelo"],
 "nota":"the sheet that matters is 1-attribute-register"}
JSON
# upsert by slug that writes the WHOLE card: one recorded again without `tags` loses them
# —and drops out of «The sources» of its area—, without `vigencia` goes back to `fechada`
# and without `lado` to `cliente`; the mirror is kept. A field is corrected with `editar-fuente`.
```

**The `nota` is what you need to know to USE it** —the quota that blocks it, the permission
that is missing, which tab of the workbook matters—, and the register reads
as a list: whatever goes there shows up as one more line on every row that carries it. What
the row already says —that the date came from the last refresh, how precisely it is known,
that the first refresh will move it— is read off the mirror line, which carries the day of
our copy next to the source's own date. With none of that to tell, a source is recorded
without a `nota`.

```bash
$API editar-fuente attribute-register <<< '{"sumarTags":["plp-taxonomia"],"fecha":"2026-09-09"}'
# `tags` replaces the whole list; `sumarTags` adds to the one already there
# {"superadaPor":"attribute-register"} marks one replaced · {"superadaPor":""} unmarks it
$API borrar /api/fuentes/<slug>   # the one recorded by mistake: leaves with its mirror (owner only)

$API sincronizada attribute-register ~/Downloads/_source.xlsx 2026-09-09
# uploads the copy, computes its sha1 and stamps the mirror; with the date it also
# moves the source's own date — the live one whose original was edited
```

The mirror lives where the files already live —the private bucket, served with a session—
and its fingerprint is what says whether the original changed without opening it. A live
source whose copy is more than **a week** old shows up in `por-sincronizar`, and the
workshop says so on its row.

**Refreshing the live ones is one command, and `/thinking` runs it in its step zero**: the
session that thinks refreshes what went stale on start and records the new source when it
shows up. Each project learns to sync with what it already has: the register is its list
—every live source with its `procedencia` and its `ref`— and the recipe per origin lives
here, once.

```bash
$API refrescar                     # the live ones awaiting refresh: fetch, compare the fingerprint, stamp
$API refrescar attribute-register  # that one, even if up to date
# closes with one line: how many up to date, how many changed, which ones unreachable, which ones go through their skill
```

| Origin | How it refreshes | When it fails, what to ask for |
|---|---|---|
| `google-sheets` · `google-docs` | The document's public export by its `ref` (the sheet's xlsx, the doc's text), no credential. The fingerprint says «up to date» or «changed»; when changed, it uploads the copy under the previous mirror's name and the date moves to today | Google answers a page instead of the file: the document's owner has to share it **by link** —«Anyone with the link», as viewer—. The line says so in those words, and you ask whoever produced it |
| `slack` · `jira` · `figma` | The profile skill that already holds the access (`/slack`, `/jira`, `/figma` within its quota), then `sincronizada <slug> <file>` | The skill says what it lacks: the workspace token, the site's API token, a View seat on the file. You get it there and come back |
| `email` · `drive` · `miro` · `mano` | A person: a dated source refreshes when its author sends another one, which enters as a new source superseding the previous | — |

**And a new source is recorded from the area where it appeared.** A link to a sheet, a
document, a channel or a file that arrives while a topic is being thought enters with
`anotar-fuente` carrying its area's tag, and `refrescar <slug>` takes its first mirror: the
area is a tag, so tying it is naming it.

**`$API accesos` lists the project's quick links**, each with the credential it carries:
the outside addresses you enter every day — the engine, the repo, the ticket board, the
design file. They belong to the whole project, and the workshop keeps them one click away
in the right-hand column.
Anote one you had to hunt for with `$API anotar-acceso <<< '{"nombre":"…","url":"https://…","nota":"staging"}'`
— it is upsert by slug, so fixing a URL that moved is the same call. When the place asks you
to sign in, `usuario` and `clave` go with it: the workshop keeps them folded under that link,
one click from the address they open. They are project material and are stored as such — in
the clear, visible to everyone inside the tenant — so what belongs here is the credential the
project team shares.

Full command list: `bitacora-api` with no arguments prints usage.
