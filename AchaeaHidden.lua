-- Copyright (C) 2026 PrincessSiren
--
-- This program is free software: you can redistribute it and/or modify it
-- under the terms of the GNU General Public License as published by the Free
-- Software Foundation, either version 3 of the License, or (at your option)
-- any later version.
--
-- This program is distributed in the hope that it will be useful, but WITHOUT
-- ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
-- FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for
-- more details. You should have received a copy of the GNU General Public
-- License along with this program. If not, see <https://www.gnu.org/licenses/>.

--[[

AchaeaHidden - diagnose when the game says an affliction landed unnamed.

One line of game output, one reflex:

  You are confused as to the effects of the venom.

is all the game says when a venom gives you an affliction without telling you
which. Nothing can be cured by name until it is known, so this clears the
queue and diagnoses, as soon as balance allows:

  clearqueue all
  queue add bal diagnose

`CLEARQUEUE ALL` and `QUEUE ADD` are HELP 4.6.1, and DIAGNOSE is AB SURVIVAL
DIAGNOSE. The line was captured from a vampire spider's bite; the harness
carries the lines around it.

It sends commands to the game unasked, which is the whole of what it does:
what it sends is a setting rather than a constant, and `hidden off` exists.
Clearing the queue first is a switch of its own, `hidden clear`, on unless
turned off. It is not gated on a class, since a venom does not care what you play.

Orion triggers on the same line and never diagnoses: it arms six symptom
checks (`ori hiddenchecks`) and counts in a counter its own comment calls not
working. The two do not conflict.

One hidden affliction can be told without a diagnose. Recklessness shows you
full health and mana whatever you really have, and every bite on record costs
health, so a bite whose prompt reads hp == maxhp and mp == maxmp in GMCP
Char.Vitals is almost surely it. Then it also sends `curing predict
recklessness` (HELP 13.7.8), so server-side curing eats the lobelia without
waiting to be told. Bleeding costs health too, so `You bleed <n> health.` with
n over 50 is checked the same way; that is where Orion runs its own check.

The vitals are read at the prompt that follows, from a one-shot prompt
trigger, not on the line: a line can reach the triggers before its prompt's
GMCP frame has arrived. It is predicted once, and not again until GMCP says
recklessness was cured, a prompt shows the vitals below full, or you log in
again. A prompt trigger needs Mudlet to mark prompts, which it does from the
game's GA unless the profile forces GA off; a look no prompt answers within
five seconds is dropped, and `hidden diag` counts how many were.

Seen working against a hunting script that clears and refills the `eb` queue
on nearly every prompt: the diagnose waits in the balance queue, which that
script leaves alone, and runs when balance returns, ahead of the attack.
`hidden send` is there if another setup needs different commands.

Against a player the diagnose can cost more than it tells you: it spends the
equilibrium a cure may need, and the clear can take a queued cure with it. So
the line is left alone when a player's attack brought it, unless `hidden pvp
on` says otherwise. Denizens are still answered. See M.onText for how the
two are told apart.

  hidden                  what it sends, and how often it has
  hidden on|off           act on the line at all
  hidden clear on|off     send `clearqueue all` first, or leave the queue be
  hidden send <a;b>       the commands after that, separated by semicolons
  hidden pvp on|off       answer the line when a player's attack brought it
  hidden gap <seconds>    how long a repeat of the line is ignored for
  hidden reckless on|off  predict recklessness when a bite leaves vitals full
  hidden diag             build stamp, trigger count, where settings are saved

]]

AchaeaHidden = AchaeaHidden or {}
local M = AchaeaHidden

M.VERSION = "0.5.1"
M.BUILD = M.BUILD or "source"   -- build.py replaces this

-- Settings, and the only keys a saved file is allowed to bring back. Filtered
-- by name and by type on the way in, so a setting dropped in a later version
-- cannot return out of an old file.
local CONFIG_DEFAULTS = {
  enabled = true,                       -- act on the line
  -- Queued on balance by name, not sent bare: DIAGNOSE needs balance, a bare
  -- one sent off balance is only kept if CONFIG USEQUEUEING is on, and one
  -- queued under `eb` shares a queue that hunting scripts clear every prompt.
  send    = "queue add bal diagnose",   -- `;` between commands
  -- Whether CLEARQUEUE ALL goes out first. A switch of its own rather than a
  -- word in `send`, so it can be turned off without retyping the rest.
  clear   = true,
  gap     = 2,                          -- seconds in which a repeat is ignored
  -- Predict recklessness when the prompt after the line shows full vitals.
  reckless = true,
  -- Whether a player's venom is answered with the clear and the diagnose. Off:
  -- the equilibrium may be what a cure is waiting for.
  pvp     = false,
}
M.CONFIG_DEFAULTS = CONFIG_DEFAULTS

M.config = M.config or {}
for key, value in pairs(CONFIG_DEFAULTS) do
  if M.config[key] == nil then M.config[key] = value end
end

-- On the module table rather than in a file-local: Mudlet keeps temp triggers
-- across a script recompile, and a fresh local would lose the id of the old
-- one and install a second, sending everything twice.
M.state = M.state or {
  triggers = {},
  seen     = 0,     -- times the line arrived
  sent     = 0,     -- times it was acted on
  last     = nil,   -- when it was last acted on, M.now()
  predicted = 0,    -- times recklessness was predicted
  prompt   = nil,   -- the pending one-shot prompt trigger's id
  watching = nil,   -- "bite" or "bleed": what that prompt is checked for
  known    = false, -- recklessness predicted or reported, and not yet cured
  promptTimer = nil, -- drops a look no prompt answers
  expired  = 0,     -- looks dropped that way
  players  = {},    -- names GMCP has listed as players, this session
  denizens = {},    -- names GMCP has listed as denizens in this room, lower case
  departed = nil,   -- the last room's, until a prompt
  struck   = nil,   -- { name, at }: the player's attack in this prompt's text
  prompted = nil,   -- a prompt has been marked since login
  unfinished = nil, -- { text, at }: a wrapped line waiting for the rest of its sentence
  spared   = 0,     -- lines left alone because a player brought them
  loaded   = "none",
}
local S = M.state

-- The game's line. A prefix rather than the whole line: Orion glues
-- stopwatches onto the ends of lines it times, and an end anchor against a
-- line somebody else has appended to never fires.
M.LINE = "You are confused as to the effects of the venom."
M.PATTERN = [[^You are confused as to the effects of the venom\.]]
-- Printed once per bleeding tick, after a `Health lost: <n> (raw).` line. No
-- end anchor, for the same reason as the venom line.
M.BLEED_PATTERN = [[^You bleed (\d+) health\.]]
local function log(message, colour)
  cecho("<" .. (colour or "orange") .. ">[AchaeaHidden]<reset> " .. message .. "\n")
end

-- ------------------------------------------------------------------- settings

function M.path()
  return getMudletHomeDir() .. "/achaea-hidden.lua"
end

function M.load()
  local path = M.path()
  if not (io.exists and io.exists(path)) then
    S.loaded = "none"
    return false
  end
  local stored = {}
  if not pcall(table.load, path, stored) then
    -- table.load runs the file as Lua, so a half-written one raises. Say so,
    -- and let M.save move it aside rather than write over it.
    S.loaded = "unreadable"
    log("could not read " .. path .. "; using the defaults", "red")
    return false
  end
  for key, default in pairs(CONFIG_DEFAULTS) do
    if type(stored[key]) == type(default) then M.config[key] = stored[key] end
  end
  S.loaded = "ok"
  return true
end

function M.save()
  local path = M.path()
  if S.loaded == "unreadable" then
    -- os.rename reports failure by returning nil, not by raising. If the file
    -- could not be moved aside, writing now would destroy the only copy.
    local ok, moved = pcall(os.rename, path, path .. ".bad")
    if not (ok and moved) then
      log("could not move " .. path .. " aside; settings not saved", "red")
      return false
    end
    S.loaded = "ok"
  end
  local out = {}
  for key in pairs(CONFIG_DEFAULTS) do out[key] = M.config[key] end
  -- table.save reports a file it could not open by returning nil and a
  -- message, not by raising, and returns nothing at all when it worked. So the
  -- message is the only sign of a failure, and pcall's own result is not one.
  local ok, _, failed = pcall(table.save, path, out)
  if not ok or failed ~= nil then
    log("could not write " .. path .. "; this setting lasts until Mudlet closes",
        "red")
    return false
  end
  return true
end

-- --------------------------------------------------------------------- reflex

--- Seconds, as fine as the client gives them.
function M.now()
  if type(getEpoch) == "function" then
    local ok, t = pcall(getEpoch)
    if ok and tonumber(t) then return tonumber(t) end
  end
  return os.time()
end

M.CLEAR = "clearqueue all"

--- The commands that go out, in order: the clear when `clear` is on, then
--- what the `send` setting holds. A clear written into `send` is dropped, so
--- the switch is the only thing that decides it: up to 0.2.0 the default
--- `send` began with one, every save wrote it to the settings file, and left
--- in it would be sent with the switch off, or twice with it on.
function M.commands()
  local out = {}
  S.dropped = false
  for cmd in (tostring(M.config.send or "") .. ";"):gmatch("(.-);") do
    cmd = cmd:match("^%s*(.-)%s*$")
    if (cmd:lower():gsub("%s+", " ")) == M.CLEAR then
      S.dropped = true
    elseif cmd ~= "" then
      out[#out + 1] = cmd
    end
  end
  -- Nothing to send is nothing sent; a clear alone would only cost the queue.
  if M.config.clear and #out > 0 then table.insert(out, 1, M.CLEAR) end
  return out
end

-- --------------------------------------------------------------- whose venom

-- How long an attack line is believed in a profile where no prompt has been
-- marked since login (GA forced off).
M.STRUCK_WAIT = 1
-- And where they have been: the prompt ends it, and this only covers GA being
-- turned off part way. Long, since on a slow line the venom can arrive well
-- after the attack.
M.LAG_WAIT = 30
-- The most text a wrapped sentence is joined into. The longest attack captured
-- is well under half of it; maps and status rows, which never end a sentence,
-- would otherwise pile up where no prompt clears them.
M.JOIN_MAX = 400

local function current(at)
  return M.now() - at <= (S.prompted and M.LAG_WAIT or M.STRUCK_WAIT)
end

--- Remember the players GMCP names. Room.Players is a list of { name = ... }
--- and Room.AddPlayer is one of them; a bare string is taken too. Names are
--- never forgotten during a session: somebody who hides or shrouds leaves the
--- room's list and can still bite, and a player seen once stays a player.
local function remember(entry)
  if type(entry) == "table" then entry = entry.name end
  if type(entry) == "string" and entry ~= "" then
    S.players = S.players or {}
    S.players[entry] = true
  end
end

function M.onPlayers()
  local room = gmcp and gmcp.Room
  if type(room) ~= "table" then return end
  if type(room.Players) == "table" then
    for _, entry in ipairs(room.Players) do remember(entry) end
  end
  remember(room.AddPlayer)
end

--- The denizens in the room, from GMCP Char.Items: `m` in an item's attrib
--- marks one. The same frames carry inventory and containers, so the location
--- is checked. None is dropped when GMCP takes it away, and the last room's
--- are kept until a prompt, since GMCP is read ahead of the text it came with:
--- a bite can be printed after the frame that says you have left.
local function addDenizen(item)
  if type(item) == "table" and type(item.name) == "string" and item.name ~= ""
     and tostring(item.attrib or ""):find("m", 1, true) then
    S.denizens = S.denizens or {}
    S.denizens[item.name:lower()] = true
  end
end

local function roomFrame(kind)
  local items = gmcp and gmcp.Char and gmcp.Char.Items
  local frame = type(items) == "table" and items[kind]
  return type(frame) == "table" and frame.location == "room" and frame or nil
end

function M.onItemsList()
  local frame = roomFrame("List")
  if not frame then return end
  S.departed, S.denizens = S.denizens, {}
  for _, item in ipairs(type(frame.items) == "table" and frame.items or {}) do
    addDenizen(item)
  end
end

function M.onItemsAdd()
  local frame = roomFrame("Add")
  if frame then addDenizen(frame.item) end
end

--- Whether a line shows a denizen in the room acting on you: its name, then
--- "you" or "your", as in "A vampire spider launches at you". A line that
--- opens with "You" is your own doing and never counts.
function M.denizenAttack(text)
  if text:find('"', 1, true) then return false end
  text = text:lower():gsub("%s+", " ")
  if text:find("^ ?you%f[%A]") then return false end
  for _, names in ipairs({ S.denizens or {}, S.departed or {} }) do
    for name in pairs(names) do
      local from, stop = text:find(name, 1, true)
      -- Whole words only: "a rat" is not in "Sara rattles your cage."
      while from and (text:sub(from - 1, from - 1):find("%a")
                      or text:sub(stop + 1, stop + 1):find("%a")) do
        from, stop = text:find(name, from + 1, true)
      end
      if from and (text:find("%f[%a]you%f[%A]", stop + 1)
                   or text:find("%f[%a]your%f[%A]", stop + 1)) then
        return true
      end
    end
  end
  return false
end

--- The player a line shows acting on you, or nil: a known player's name with
--- "you" or "your" somewhere after it, as in "<Name> sinks his fangs into
--- your body and you wince in pain." A denizen's bite names no player. Speech
--- is skipped, since a tell has both words in it.
function M.attacker(text)
  if type(text) ~= "string" or text:find('"', 1, true) then return nil end
  local name
  for word in text:gmatch("%a+") do
    if name and (word == "you" or word == "your") then return name end
    if not name and S.players and S.players[word] then name = word end
  end
  return nil
end

--- Who a line shows acting on you: "player", "denizen" or nil, and the
--- player's name.
local function actor(text)
  local name = M.attacker(text)
  if name then return "player", name end
  return M.denizenAttack(text) and "denizen" or nil
end

--- Every line of game text, while `pvp` is off. The last one to act on you
--- before the venom line is the one that brought it, so a denizen's bite
--- takes the place of an ally's line above it.
---
--- With the game's own wrapping on (CONFIG SCREENWIDTH) a long attack arrives
--- as several lines, the name on one and "you" on the next. So a line that
--- names nobody acting on you is read again joined to the unfinished one
--- before it. A line on its own comes first: another package can append text
--- after a full stop, and then the line only looks unfinished. For the same
--- reason a closing bracket ends a line, and "You" always starts one.
function M.onText(text)
  if M.config.pvp or type(text) ~= "string" then return end
  local who, name = actor(text)
  local part = S.unfinished
  if not who and part and current(part.at) and not text:find("^%s*You%f[%A]") then
    text = (part.text .. " " .. text):sub(-M.JOIN_MAX)
    who, name = actor(text)
  end
  if who == "player" then
    S.struck = { name = name, at = M.now() }
  elseif who == "denizen" then
    S.struck = nil
  end
  S.unfinished = not who and not text:find("[%.!%?\"%)%]]%s*$")
                 and { text = text, at = M.now() } or nil
end

--- A prompt ends the text an attack and its venom line share.
local function forgetAttack()
  S.struck, S.unfinished = nil, nil
end

function M.onPromptLine()
  S.prompted, S.departed = true, nil
  forgetAttack()
end

--- Whether the last attack on you since the prompt was a player's. The attack
--- that brought a venom line is printed above it, under the same prompt.
function M.byPlayer()
  return S.struck ~= nil and current(S.struck.at)
end

-- ----------------------------------------------------------------- recklessness

M.RECKLESS = "curing predict recklessness"
-- A bleed has to be worth more than this to be checked. Orion's threshold,
-- kept: a small tick and a regeneration tick in the same prompt could cancel
-- and leave a prompt full for an honest reason. Eleven ticks are on record,
-- 7 to 60, and the ten with a prompt after them each took exactly its amount.
M.BLEED_MIN = 50

--- Whether a Char.Vitals table reads full health and full mana. Achaea sends
--- the numbers as strings, so they are read through tonumber.
function M.fullVitals(v)
  if type(v) ~= "table" then return false end
  local hp, maxhp = tonumber(v.hp), tonumber(v.maxhp)
  local mp, maxmp = tonumber(v.mp), tonumber(v.maxmp)
  if not (hp and maxhp and mp and maxmp) or maxhp <= 0 or maxmp <= 0 then
    return false
  end
  return hp == maxhp and mp == maxmp
end

local function on() return M.config.enabled and M.config.reckless end

-- How long a look waits for a prompt before it is dropped. Prompts come
-- with every block of output, so a look this old is one no prompt will
-- answer: GA forced off in the profile, or the connection gone.
M.PROMPT_WAIT = 5

--- Ask for the vitals at the next prompt. Not read here: Mudlet raises a GMCP
--- event as soon as it reads the frame, but text reaches the triggers either
--- at the GA that ends the prompt or, when a network read ends mid-prompt,
--- at the end of that read (cTelnet::gotRest once GA has been seen, at both
--- Mudlet-4.22.0 and 5.0.1). In the second case the frame in hand on the line
--- is the prompt *before* the bite, which is usually full. A line is marked
--- as the prompt only when the GA itself is read (cTelnet::processSocketData
--- pushes '\xff' there unless mFORCE_GA_OFF), so by the time the prompt
--- trigger runs, every frame sent ahead of the GA has been handled. That the
--- vitals frame comes ahead of the GA is Achaea's ordering, not a capture;
--- Orion's GMCP echoes printing above the lines they came with agree with it.
--- One prompt trigger covers a bite and a bleed in the same prompt.
function M.watch(by)
  if not on() then return false end
  if S.watching ~= "bite" then S.watching = by end
  if not S.prompt then
    S.prompt = tempPromptTrigger(function() M.onPrompt() end, 1)
    S.promptTimer = tempTimer(M.PROMPT_WAIT, function() M.expire() end)
  end
  return true
end

local function unwatch()
  if S.prompt then pcall(killTrigger, S.prompt) end
  if S.promptTimer then pcall(killTimer, S.promptTimer) end
  S.prompt, S.promptTimer, S.watching = nil, nil, nil
end

--- No prompt came. Predicting here would read whatever frame is newest,
--- which may be a later prompt healed back to full, so nothing is sent.
function M.expire()
  if not S.prompt then return false end
  unwatch()
  S.expired = (S.expired or 0) + 1
  return true
end

--- The prompt after a bite or a bleed. Expires after one firing.
function M.onPrompt()
  local by = S.watching
  if S.promptTimer then pcall(killTimer, S.promptTimer) end
  S.prompt, S.promptTimer, S.watching = nil, nil, nil
  if not by or not on() or S.known then return false end
  if not M.fullVitals(gmcp and gmcp.Char and gmcp.Char.Vitals) then return false end
  S.known = true
  S.predicted = (S.predicted or 0) + 1
  -- Inside a trigger, on the prompt line: the same newline rule as the
  -- venom line's alert.
  cecho("\n<orange>[AchaeaHidden]<reset> full health and mana after " ..
        (by == "bleed" and "bleeding" or "the bite") .. ": " .. M.RECKLESS)
  send(M.RECKLESS)
  return true
end

--- Whether a GMCP affliction frame names recklessness. Remove arrives as a
--- list of names (Orion iterates it that way, and printed "Cured Aff:
--- recklessness" off one while it was hidden); Add as one { name = ... }.
--- Either shape is taken for either, as Room.RemovePlayer taught.
local function names(frame, aff)
  if type(frame) == "string" then return frame == aff end
  if type(frame) ~= "table" then return false end
  if frame.name == aff then return true end
  for _, entry in pairs(frame) do
    if entry == aff or (type(entry) == "table" and entry.name == aff) then return true end
  end
  return false
end

--- Pinned vitals cannot read below full, so a frame that does says the
--- recklessness predicted earlier is gone.
function M.onVitals()
  if S.known and not M.fullVitals(gmcp and gmcp.Char and gmcp.Char.Vitals) then
    S.known = false
  end
end

function M.onAffAdd()
  local a = gmcp and gmcp.Char and gmcp.Char.Afflictions
  if a and names(a.Add, "recklessness") then S.known = true end
end

--- A List naming it says it is known. One without it is not read as a cure:
--- a prediction need not appear in the List, and forgetting on it would
--- re-send the prediction while still reckless.
function M.onAffList()
  local a = gmcp and gmcp.Char and gmcp.Char.Afflictions
  if a and names(a.List, "recklessness") then S.known = true end
end

--- A new login starts with nothing predicted, and no prompt seen yet.
function M.onLogin()
  S.known = false
  S.prompted = nil
  forgetAttack()
end

function M.onAffRemove()
  local a = gmcp and gmcp.Char and gmcp.Char.Afflictions
  if a and names(a.Remove, "recklessness") then S.known = false end
end

--- Safe on any line: anything but the venom line does nothing.
function M.onLine(text)
  if type(text) ~= "string" or text:sub(1, #M.LINE) ~= M.LINE then return false end
  S.seen = S.seen + 1
  if not M.config.enabled then return false end
  -- Watched on every line, inside the gap too: of two bites in one breath,
  -- the second may be the one that brought recklessness.
  M.watch("bite")
  -- Before the gap is touched, so a player's bite does not hold off the
  -- answer to a denizen's. The look above stays: it spends no balance.
  if not M.config.pvp and M.byPlayer() then
    S.spared = (S.spared or 0) + 1
    return false
  end
  -- Two bites in one breath want one diagnose, not two fighting over the queue.
  local now = M.now()
  if S.last and now - S.last < (tonumber(M.config.gap) or 0) then return false end
  local commands = M.commands()
  if #commands == 0 then return false end
  S.last = now
  S.sent = S.sent + 1
  -- A trigger's echo lands on the line that fired it, so the alert starts
  -- with a newline of its own. It ends without one, and goes out before the
  -- commands: Mudlet's echo of a sent command starts a new line by itself when
  -- the last line is not empty (TConsole::printCommand), so a newline of ours
  -- on either side of the sends is a blank line. Sending first and echoing
  -- "\n" after was seen to print one; this order was watched live and prints
  -- none.
  cecho("\n<orange>[AchaeaHidden]<reset> hidden affliction: " ..
        table.concat(commands, ", "))
  for _, cmd in ipairs(commands) do send(cmd) end
  return true
end

--- The bleeding line, with the amount the trigger captured.
function M.onBleed(amount)
  local n = tonumber(amount)
  if not (n and n > M.BLEED_MIN) then return false end
  return M.watch("bleed")
end

-- ------------------------------------------------------------------- commands

--- The one renderer for "is this on, and what does it do".
function M.statusLine()
  local commands = M.commands()
  return "status: " .. (M.config.enabled and "ON" or "OFF") .. ", sends " ..
         (#commands > 0 and table.concat(commands, ", ") or "nothing") ..
         (M.config.pvp and "" or " except on a player's venom") ..
         " - line seen " .. S.seen .. ", acted on " .. S.sent ..
         ", left to you " .. (S.spared or 0) ..
         "; recklessness " .. (M.config.reckless and "predicted on full vitals" or "not predicted") ..
         " (" .. (S.predicted or 0) .. " so far)"
end

function M.report()
  log(M.statusLine())
  for _, row in ipairs(M.COMMANDS or {}) do
    echo(string.format("  %-22s %s\n", row.usage, row.help))
  end
end

--- What a switch was just set to, ahead of the status line: that opens with
--- the whole package's ON, which on its own reads as the answer to `off`.
local function confirm(name, on, means)
  log(name .. ": " .. (on and "ON" or "OFF") .. ", " .. means)
  log(M.statusLine())
end

function M.setEnabled(on)
  M.config.enabled = on and true or false
  M.save()
  log(M.statusLine())
  return M.config.enabled
end

function M.setClear(on)
  M.config.clear = on and true or false
  M.save()
  confirm("clear", M.config.clear, M.config.clear
          and M.CLEAR .. " goes out before the rest" or "the queue is left alone")
  return M.config.clear
end

function M.setReckless(on)
  M.config.reckless = on and true or false
  M.save()
  confirm("reckless", M.config.reckless, M.config.reckless
          and "recklessness is predicted on full vitals" or "recklessness is not predicted")
  return M.config.reckless
end

function M.setPvp(on)
  M.config.pvp = on and true or false
  forgetAttack()
  M.save()
  confirm("pvp", M.config.pvp, M.config.pvp
          and "a player's venom is answered too" or "a player's venom is left alone")
  return M.config.pvp
end

function M.setSend(text)
  M.config.send = tostring(text or "")
  M.save()
  log(M.statusLine())
  local commands = M.commands()
  -- Typed here it is dropped, which the status line shows only by omission.
  if S.dropped then
    log("a " .. M.CLEAR .. " in send is ignored; `hidden clear on|off` decides it")
  end
  return commands
end

function M.setGap(seconds)
  local n = tonumber(seconds)
  if not n or n < 0 then
    log("gap wants a number of seconds, 0 or more", "red")
    return M.config.gap
  end
  M.config.gap = n
  M.save()
  log("a repeat inside " .. n .. "s is ignored")
  return n
end

function M.diag()
  log("AchaeaHidden " .. M.VERSION .. " build " .. M.BUILD)
  echo("  " .. M.statusLine() .. "\n")
  echo("  pattern:   " .. M.PATTERN .. "\n")
  echo("  bleeding:  " .. M.BLEED_PATTERN .. " (over " .. M.BLEED_MIN .. ")\n")
  echo("  gap:       " .. tostring(M.config.gap) .. "s\n")
  echo("  triggers:  " .. #S.triggers .. " (4 is right; more means a second copy)\n")
  local players = 0
  for _ in pairs(S.players or {}) do players = players + 1 end
  echo("  pvp:       " .. (M.config.pvp and "answered" or "left alone") ..
       "; " .. players .. " player names known\n")
  echo("  reckless:  " .. (S.known and "predicted or reported, not yet cured" or "not known") ..
       (S.prompt and "; checking the next prompt" or "") .. "\n")
  echo("  dropped:   " .. (S.expired or 0) .. " looks no prompt answered in " ..
       M.PROMPT_WAIT .. "s (more than none: is GA forced off?)\n")
  echo("  settings:  " .. M.path() .. " (" .. S.loaded .. ")\n")
end

-- --------------------------------------------------------------- start / stop

-- The name Mudlet knows the package by, which is what its uninstall event
-- carries. build.py has the same string; the harness holds the two together.
M.PACKAGE = "AchaeaHidden"

function M.stop()
  for _, id in ipairs(S.triggers) do pcall(killTrigger, id) end
  S.triggers = {}
  forgetAttack()
  unwatch()
  -- `or {}`: the state table outlives a recompile, so one made by a version
  -- that kept no handlers has no such key.
  for _, id in ipairs(S.handlers or {}) do pcall(killAnonymousEventHandler, id) end
  S.handlers = {}
  return true
end

--- Removing the package takes its aliases and its script and leaves a temp
--- trigger behind, still sending commands with no `hidden off` left to stop
--- it. `sysUninstall` rather than `sysUninstallPackage`: it is the one event
--- raised however the package was installed, and one installed through the
--- Module Manager never raises the other. Mudlet raises it before it removes
--- anything, for every package, so the name is checked. An upgrade or a
--- module sync is an uninstall and an install: the new copy's script starts
--- it again.
function M.onUninstall(_, name)
  if name ~= M.PACKAGE then return false end
  M.stop()
  return true
end

function M.start()
  M.stop()
  S.triggers = {
    tempRegexTrigger(M.PATTERN, function() M.onLine(line) end),
    tempRegexTrigger(M.BLEED_PATTERN, function() M.onBleed(matches[2]) end),
    tempRegexTrigger("^.", function() M.onText(line) end),
    tempPromptTrigger(function() M.onPromptLine() end),
  }
  S.handlers = {
    registerAnonymousEventHandler("sysUninstall", M.onUninstall),
    registerAnonymousEventHandler("gmcp.Char.Vitals", function() M.onVitals() end),
    registerAnonymousEventHandler("gmcp.Char.Afflictions.Add", function() M.onAffAdd() end),
    registerAnonymousEventHandler("gmcp.Char.Afflictions.Remove", function() M.onAffRemove() end),
    registerAnonymousEventHandler("gmcp.Char.Afflictions.List", function() M.onAffList() end),
    registerAnonymousEventHandler("gmcp.Char.Name", function() M.onLogin() end),
    registerAnonymousEventHandler("gmcp.Room.Players", function() M.onPlayers() end),
    registerAnonymousEventHandler("gmcp.Room.AddPlayer", function() M.onPlayers() end),
    registerAnonymousEventHandler("gmcp.Char.Items.List", function() M.onItemsList() end),
    registerAnonymousEventHandler("gmcp.Char.Items.Add", function() M.onItemsAdd() end),
  }
  -- Whoever was already in the room when the package was installed.
  M.onPlayers()
  M.onItemsList()
  return true
end

M.load()
M.start()
