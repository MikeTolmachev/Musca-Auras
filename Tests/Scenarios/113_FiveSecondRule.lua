-- The "5 sec rule" bar of the class packs starts on every cast of the player that costs mana, whatever the spell,
-- and turns green in its last second.
return function(test)
  local INNER_FIRE, SHOOT, FLASH_HEAL, FORM_SPELL, RAGE_SPELL = 588, 5019, 2061, 1, 2
  local function Cost(amount, powerType, aura)
    return { type = powerType or 0, cost = amount, requiredAuraID = aura or 0, hasRequiredAura = false }
  end
  local costs = {
    [INNER_FIRE] = { Cost(50) }, [FLASH_HEAL] = { Cost(125) }, [RAGE_SPELL] = { Cost(15, 1) },
    -- A cost tied to an aura the player does not have.
    [FORM_SPELL] = { Cost(80, 0, 768) },
  }
  C_Spell.GetSpellPowerCost = function(spell) return costs[spell] end

  local displays = {}
  local transmit = dofile("Tests/Packs/Pretre/PackPretre.lua")
  displays[transmit.d.id] = transmit.d
  local id
  for _, child in ipairs(transmit.c) do
    displays[child.id] = child
    if child.id:find("5 sec rule", 1, true) then id = child.id end
  end
  assert(id, "no 5 sec rule bar in the priest pack")
  test.Units.DefineUnit("player", { name = "Tester", class = "PRIEST", level = 60 })
  test.Loader.LoadAddon(test.tocPath, "WeakAuras", { displays = displays })
  test.Environment.Advance(1)

  local cast = 0
  local function Send(spell)
    cast = cast + 1
    WeakAuras.ScanUnitEvents("UNIT_SPELLCAST_SENT", "player", "Target", "Cast-" .. cast, spell)
    -- Events are handled on the next frame.
    test.Environment.Advance(0.1)
    return "Cast-" .. cast
  end
  local function Succeed(guid, spell)
    WeakAuras.ScanUnitEvents("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spell, 7)
    test.Environment.Advance(0.1)
  end
  local function Shown()
    local state = WeakAuras.GetTriggerStateForTrigger(id, 1)[""]
    return state and state.show or false
  end
  local function Green()
    local region = WeakAuras.GetRegion(id)
    local red, green = region.color_anim_r or region.color_r, region.color_anim_g or region.color_g
    return green == 1 and red < 0.5
  end

  for name, spell in pairs({ wand = SHOOT, rage = RAGE_SPELL, form = FORM_SPELL }) do
    Succeed(Send(spell), spell)
    assert(not Shown(), name .. ": bar started by a cast without mana cost")
  end

  Succeed(Send(INNER_FIRE), INNER_FIRE)
  assert(Shown(), "Inner Fire did not start the bar")
  assert(not Green(), "green with five seconds left")
  test.Environment.Advance(2)
  Succeed(Send(SHOOT), SHOOT)
  test.Environment.Advance(2.3)
  assert(Shown() and Green(), "not green in the last second")
  -- A new cast restarts the five seconds and the first color.
  Succeed(Send(FLASH_HEAL), FLASH_HEAL)
  test.Environment.Advance(3.5)
  assert(Shown() and not Green(), "bar not restarted by the second cast")
  test.Environment.Advance(1.6)
  assert(not Shown(), "bar still shown after five seconds")

  -- Free when sent: the buff is used up, so the full cost is back, when the cast succeeds.
  local paid = costs[FLASH_HEAL]
  costs[FLASH_HEAL] = { Cost(0) }
  local guid = Send(FLASH_HEAL)
  costs[FLASH_HEAL] = paid
  Succeed(guid, FLASH_HEAL)
  assert(not Shown(), "bar started by a free cast")
  -- Queued behind a free cast: free when sent, paid from the start of its cast time.
  local function Event(event, castGUID)
    WeakAuras.ScanUnitEvents(event, "player", castGUID, FLASH_HEAL, 7)
    test.Environment.Advance(0.1)
  end
  costs[FLASH_HEAL] = { Cost(0) }
  guid = Send(FLASH_HEAL)
  costs[FLASH_HEAL] = paid
  Event("UNIT_SPELLCAST_START", guid)
  Succeed(guid, FLASH_HEAL)
  assert(Shown(), "bar not started by a paid cast queued behind a free one")
  test.Environment.Advance(5.1)
  -- The free buff comes during the cast: this cast was already paid.
  guid = Send(FLASH_HEAL)
  Event("UNIT_SPELLCAST_START", guid)
  costs[FLASH_HEAL] = { Cost(0) }
  Succeed(guid, FLASH_HEAL)
  assert(Shown(), "bar not started by a cast paid before the free buff")
  test.Environment.Advance(5.1)
  -- A failed cast starts nothing and its noted cost is forgotten.
  for _, event in ipairs({ "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" }) do
    costs[FLASH_HEAL] = paid
    guid = Send(FLASH_HEAL)
    Event(event, guid)
    assert(not Shown(), event .. " started the bar")
    costs[FLASH_HEAL] = { Cost(0) }
    Succeed(guid, FLASH_HEAL)
    assert(not Shown(), event .. " kept the noted cost")
  end
  costs[FLASH_HEAL] = paid
  -- A cast without its "sent" event is judged on the current cost.
  Succeed("Cast-unsent-wand", SHOOT)
  assert(not Shown(), "bar started by an unsent cast without mana cost")
  Succeed("Cast-unsent", FLASH_HEAL)
  assert(Shown(), "bar not started without UNIT_SPELLCAST_SENT")
end
