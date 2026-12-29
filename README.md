# AchaeaHidden

[![mpkg](https://img.shields.io/badge/mpkg-AchaeaHidden-blue)](https://packages.mudlet.org/packages/achaeahidden)
[![release](https://img.shields.io/github/v/release/PrincessSiren/achaea-hidden)](../../releases/latest)

When a venom gives you an affliction without saying which, clear the queue and
diagnose.

The game's whole notice is one line:

```
You are confused as to the effects of the venom.
```

On that line the package sends

```
clearqueue all
queue add bal diagnose
```

and says so on a line of its own. The diagnose runs as soon as you have
balance: at once if you have it, otherwise when it returns. A second bite
inside two seconds sends nothing more. It is not gated on a class.

It also looks at the prompt that follows. If that reads full health **and**
full mana, the bite has almost certainly given you recklessness, and it sends
the line below. A bleeding tick of more than 50 health is checked the same way.

```
curing predict recklessness
```

so server-side curing treats it without waiting for the diagnose. See
[Recklessness](#recklessness) below.

Since 0.5.0 it leaves a player's venom alone unless you turn on `hidden pvp`. See
[Against players](#against-players).

## Install

In Mudlet, type `mpkg install AchaeaHidden`. Or install `AchaeaHidden.mpackage`
from the [latest release](../../releases/latest), or build it yourself with
`python3 build.py`.

A release is one pinned version: it is tagged `v<version>`, and the `.mpackage`
attached to it is built from that tag. `hidden diag` prints the build stamp
`build.py` printed; if the two differ, Mudlet is running an older install.

## Commands

| command | what it does |
| --- | --- |
| `hidden` | whether it is on, what it sends, how often the line has been seen and acted on |
| `hidden on\|off` | act on the line at all (on by default) |
| `hidden clear on\|off` | send `clearqueue all` first, or leave the queue alone (on by default) |
| `hidden send <a;b>` | the commands it sends after that, separated by semicolons |
| `hidden pvp on\|off` | answer the line when a player's attack brought it, or only a denizen's (off by default) |
| `hidden gap <seconds>` | how long a repeat of the line is ignored for (2) |
| `hidden reckless on\|off` | predict recklessness when the prompt after a bite or a bleed reads full (on by default) |
| `hidden diag` | build stamp, trigger count, where settings are saved |

A `send` you have set is saved and kept across upgrades, so a new default does
not replace it. `hidden send queue add bal diagnose` is the current default.

`hidden clear` alone decides whether the queue is cleared. Up to 0.2.0
`clearqueue all` was the first command in `send`, and a settings file saved by
that version still holds it there; one found in `send` is dropped, so
`hidden clear off` works on an upgraded install and `on` does not clear twice.
`hidden send` says so when you type one into it.
With it off, whatever was queued stays queued and the diagnose joins it. That
has not been run in a live client.

The game has no command called `hidden`: sent past the alias, it answers
"I'm sorry, I don't know what "hidden" does." So the prefix shadows nothing.

Settings are saved to `achaea-hidden.lua` in the profile directory. A file
that cannot be read is renamed to `achaea-hidden.lua.bad` at the next save
and is not written over.

## What it rests on

- **The line** was captured from a vampire spider's bite: the attack, a
  `Health lost` line, then the line above and nothing naming an affliction.
  A huge rat's claw prints the same line. So do two of an infested Vertani's
  attacks, and the puff of spores it sprays when it is hit. So the line is
  not one creature's.
  The harness carries those lines and fires the live trigger on them. The
  pattern is anchored at the start and not at the end, because other packages
  append their own text to lines they time.
- **`CLEARQUEUE ALL` and `QUEUE ADD <queue> <command>`** are `HELP 4.6.1`.
- **`DIAGNOSE`** is `AB SURVIVAL DIAGNOSE`: `DIAGNOSE/DIAG [ME]`, at a cost
  of 1.00 seconds of equilibrium. It also needs balance, which the scroll
  does not say and the game does: sent off balance it answers "You must
  regain balance first."

## Against players

A diagnose spends equilibrium: a second by the scroll, 1.5 seconds in the
fight this came from. Against a player that can be the equilibrium a cure
needs, and `clearqueue all` can remove a cure you had queued. In that fight a
serpent's bite, with confusion up, set off a diagnose just ahead of a cure
sent by hand, and the cure landed about a second and a half late.

So the line is left alone when a player's attack brought it, and denizens are
answered as before, even with players in the room. `hidden pvp on` answers
players too, which is what every version before 0.5.0 did.

**How it tells.** The attack is printed above the venom line, under the same
prompt:

```
<Name> sinks his fangs into your body and you wince in pain.
You are confused as to the effects of the venom.
```

The package looks there for a line with a player's name and, after it, "you"
or "your". The names are the ones GMCP has listed in `Room.Players` and
`Room.AddPlayer` since the package was loaded. They are kept when somebody
leaves the list, since a player who hides can still bite. An attack the game
has wrapped over several lines is read as one. If a denizen in the room
(`Char.Items`) acts on you after the player does, the venom is the denizen's:
the last one to act decides.

- The recklessness check still runs on a player's venom, because the
  prediction spends no balance. `hidden reckless off` turns it off.
- A player GMCP has not listed since the package was loaded, such as one
  hidden since before you met, is not recognised, so their venom is still
  answered.
- Any line with a player's name and then "you" or "your" counts, whoever is
  acting: an ally healing you, or your own "You quickly prick <Name> with your
  dirk." A denizen's bite printed after it still counts as the denizen's, but
  only if GMCP listed that denizen in the room and the line names it.
- A player's pet is a denizen to GMCP, so venom it brings is answered.
- `hidden` counts the lines it left to you.

This has not been run in a live client. The harness drives it with the lines
above.

## Recklessness

Recklessness makes your prompt show full health and mana, whatever you
really have. That makes it the one hidden affliction you can spot without a
diagnose, because a bite always costs health. Every bite on record took 230
to 640 health off its prompt, except for the ones that left it reading
exactly full.

The clearest capture is two giant vampire spider bites in a row. The prompt
read `H:4060|100% M:4994|100%` through both bites and through a toxic relapse.
Then curing touched the tree, the game printed "Prudence rules your psyche
once again.", and the very next prompt read `H:1920|47%`. Another capture
shows the signature from a prompt that was not full: a bite took 444 health
off `H:4039|99%`, and the prompt after it read `H:4060|100% M:4994|100%`.

So after the venom line the package reads GMCP `Char.Vitals` at the next
prompt and checks `hp == maxhp` and `mp == maxmp`. If both are true it sends
`CURING PREDICT <affliction>` ("Tell the system that you think you have an
affliction", `HELP 13.7.8`) on an alert line of its own.

**Why at the prompt and not on the line.** Mudlet handles a GMCP frame the
moment it arrives. Text usually waits for the game's end-of-prompt marker,
so the frame is normally in hand by the time a trigger sees the line. But
when a network read ends partway through a prompt, Mudlet passes the text it
has to the triggers straight away (`cTelnet::gotRest`, at both 4.22.0 and
5.0.1). A trigger on the bite line would then read the vitals of the prompt
*above* the bite, which are usually full, and predict recklessness that is
not there. Three bites on record came right after a full prompt and left
3420 to 3791 below the line. So the package sets up a one-shot prompt
trigger on the line and reads the vitals there. Mudlet marks a line as the
prompt only when it reads the GA, so by then every GMCP frame sent ahead of
the GA has been handled. That Achaea sends the vitals frame ahead of the GA
is its usual ordering rather than something captured; Orion's GMCP echoes
printing above the lines they came with agree with it.

**It needs Mudlet to see prompts.** Mudlet marks prompts from the game's GA
signal, unless the profile has GA forced off. Then no prompt trigger fires,
and the package drops a look that no prompt answers within five seconds
without predicting anything. `hidden diag` counts the dropped looks, so a
number above zero there means the check is not working in that profile.

**Once, not every prompt.** While you are reckless every prompt reads full,
so the package predicts once and then waits. It forgets the prediction when
GMCP reports recklessness cured (`Char.Afflictions.Remove`, which Orion
printed as "Cured Aff: recklessness" in the capture above, while the
affliction was hidden), or when a prompt reads below full, which pinned
vitals cannot, or when you log in again. If GMCP names recklessness outright
(`Char.Afflictions.Add`, or a `Char.Afflictions.List` that includes it)
there is nothing to predict.

A second bite inside the gap sends no second diagnose but is still checked,
since it may be the one that brought recklessness. A bite and a bleed in the
same prompt are checked once. `hidden off` stops all of this along with
everything else.

**Bleeding is checked the same way.** `You bleed <n> health.` costs health
just as a bite does, so when `n` is over 50 the next prompt is checked too.
Eleven bleeding ticks are on record, from 7 to 60. Ten have a prompt after
them, and each of those took exactly its amount off it; the eleventh is the
last line of its capture. The threshold is the one Orion uses for its own
check on this line. A small tick could be cancelled out by a regeneration
tick in the same prompt, leaving the prompt full for an honest reason. That
has not been seen, and no bleed while reckless has been captured either.

Settled by a later capture, two infested Vertani hunted on 0.3.1:

- **GMCP is fooled the same way the prompt is.** The prompts in every capture
  are Orion's custom prompt, which replaces the game's and is drawn entirely
  from `gmcp.Char.Vitals` (its `Custom prompt` and `Vitals` scripts). So a
  hit that printed `Health lost: 716 (physical blunt).` at `H:2177|53%`,
  followed by a prompt reading `H:4060|100% … +1883h`, is a `Char.Vitals`
  frame reading full.
- **A lobelia cure sends `Char.Afflictions.Remove`.** Orion printed "Cured
  Aff: recklessness" from that frame just before "You eat a lobelia seed." and
  "Prudence rules your psyche once again.", and again for a `FOCUS MIND` cure.
  It never printed "Gained Aff: recklessness", even after a diagnose had named
  it.

Not yet verified:

- **What a prediction costs when it is wrong.** Curing would presumably eat
  lobelia for an affliction you do not have. A miss needs a bite that does no
  damage, or one that lands exactly as health regenerates back to full, and
  neither has been seen.
- **Where the alert lands.** It is printed from the prompt trigger, on the
  prompt line, starting a line of its own the way the diagnose alert does.
  The diagnose alert's layout was watched live; this one has not been.

## If you run Orion

Orion triggers on the same line and does not diagnose. With `ori hiddenchecks`
on, it tries six symptom checks: hold breath for asthma, touch mindseye for
paralysis, and so on. That finds those six and nothing else. The two packages
do not conflict.

Orion also has a recklessness check of its own (`ori.ssc.recklessCheck`). On
the venom line it runs only when the vitals *before* the bite were short on
both health and mana. Mana is nearly always full while hunting, so in practice
it never fires there. On the bleeding line it runs in the trigger, on the
vitals in hand at that moment, and skips an affliction it has already
predicted or been told about. So on a reckless bleed both packages can send
the prediction, once each. What the game does with a second prediction of the
same affliction has not been seen.

## What a live run shows

Five bites while hunting with Orion and Orifox, which clears and refills the
`eb` queue with `queue addclear eqbal` on nearly every prompt. Each time the
bite landed off balance, and each time (abridged: Mudlet's echo of the two
commands and the prompts between are left out):

```
You are confused as to the effects of the venom.
[AchaeaHidden] hidden affliction: clearqueue all, queue add bal diagnose
[System]: All queued commands cleared.
[System]: Added DIAGNOSE to your balance queue.
...
[System]: Queued eb commands cleared.
[System]: Added HUNTING_ATTACK to your eb queue.
You have recovered balance on all limbs.
[System]: Running queued eb command: DIAGNOSE
You are:
afflicted by a crippled left arm.
Equilibrium used: 1.00s.
```

The diagnose waits in the balance queue, the hunting script's `addclear` does
not remove it, and it runs ahead of the re-queued attack when balance returns.
Server-side curing then cured what it named.

**The `[System]` lines do not reliably say which queue an entry is in.** Above,
the diagnose is added to the balance queue and runs as a "queued eb command".
In all seventeen runs on record the label read *eb* when the hunting script's
attack was queued behind the diagnose, and *balance* when the diagnose was
alone. That is a pattern in those runs, not a rule anyone has stated. In one
run, `QUEUE LIST` showed `balance  diagnose` one prompt before the diagnose ran
under the *eb* label. `QUEUE LIST` is the only thing that says which queue an
entry is in.

**What it costs: about a second per bite, and once a whole attack.** The
diagnose spends a second of equilibrium, so the attack queued behind it fails
with "You must regain equilibrium first", is queued again by the server piece
by piece, and lands when equilibrium returns. The queue holds ten commands
across all types (`HELP 4.6.1`). In one of the five bites the attack alias
was seven commands long, the last piece got "Your queue is full", and that
piece was the attack itself: that round's hit was lost, not delayed.

### Why the balance queue

Four forms were tried against the same hunting setup.

| sent | result |
| --- | --- |
| `diagnose` | Works, three bites in three, but only because the server queues a refused command itself. With `CONFIG USEQUEUEING OFF` it would simply be refused. |
| `queue add eb diagnose` | Does not work. The game confirms "Added DIAGNOSE to your eb queue.", then the hunting script's `addclear eqbal` clears it with its own attack: three bites, no diagnosis. |
| `queue add bal diagnose` | Works, five bites in five. Nothing is refused first while equilibrium is up, so then it should not depend on that setting. With equilibrium down it is refused and queued again by the server (see [Seen since](#seen-since)), which may depend on it. It was not tried with the setting off. This is the default. |
| `queue add full diagnose` | Did not run, one bite in one, during the fight or after it. `full` also waits on not being paralysed, and paralysis turned up straight after that bite. `QUEUE LIST` afterwards still showed it queued, with health, equilibrium and balance all up. |

`ADDCLEAR` removes commands "of the specified queue type" (`HELP 4.6.1`), so
an entry in the balance queue is out of reach of a script that owns `eb`.

`DIAGNOSE` typed by hand runs while seated and while paralysed, and reports
both. By `HELP 4.6.1` the `free`, `freestand` and `full` queues wait on not
being paralysed, and the last two on standing, so they wait on conditions the
command does not need. Only `full` was tried.

### Seen since

Three cases not covered above were captured in one later hunt against two
infested Vertani:

- **`queue add bal diagnose` with balance already up runs at once.** "Added
  DIAGNOSE to your balance queue." is followed straight away by "Running queued
  balance command: DIAGNOSE".
- **With balance up and equilibrium down, the diagnose moves to the
  equilibrium queue.** It runs from the balance queue, is refused ("You must
  regain equilibrium first."), and the game answers "diagnose was added to
  your equilibrium queue.". It then ran when equilibrium returned. This is the
  server queuing a refused command, as with the bare `diagnose` above, so it
  may also depend on `CONFIG USEQUEUEING`. That has not been tried.
- **A diagnose that runs while you are stunned is lost.** It ran, the game
  answered "You are too stunned to be able to do anything.", no diagnosis
  printed, and it was not queued again. Nothing more was diagnosed until the
  next venom line. Being bound has not been captured.

### Not seen

- A hunting script that clears the balance queue too, or no hunting script.

`hidden send` changes the commands without a rebuild.

## Build and test

```bash
python3 build.py
luajit -e "assert(loadfile('AchaeaHidden.lua'))"
luajit test_harness.lua
```

To send a patch, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

GPL-3.0-or-later. See [LICENSE](LICENSE), which is also shipped inside the
built `.mpackage`.
