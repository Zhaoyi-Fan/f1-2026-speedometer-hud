-- Vehicle-specific, read-only telemetry and replay adapters.
-- The v0.9.1 Pro stream is an immutable compatibility contract. See DATA-CONTRACT.md.
local M = {}
local PRO_ID, VANILLA_ID = 'vrc_formula_alpha_2026_csp', 'vrc_formula_alpha_2026'
local FA25_ID = 'vrc_formula_alpha_2025_csp'
local MAX_CARS, PRO_DIVISOR, NATIVE_DIVISOR = 22, 2, 1
local STRATEGIES = { 'LOW', 'MEDIUM', 'HIGH', 'NODEPLOY' }
-- Native hybrids: cars whose energy system is AC's own ERS and whose aero mode is AC's own DRS component,
-- read through the same native fields as the standard FA26. Each profile is exact to one car ID and was
-- taken from that car's data files (2026-09-28):
--   aero        what the DRS component moves: 'sm' = both wings, a Straight Mode; 'drs' = the rear flap
--   maps        the MGU-K delivery programs, index 0 first: the contract a recorded program index is
--               trusted against, and the names a replay shows
--   inputFloor  how far below zero the car's own delivery tables can take kersInput with the throttle
--               closed (SP Mod's throttle tables start at -0.005): such a value is a zero request, and
--               anything lower is rejected
local SP_MOD_2026 = { aero = 'drs', inputFloor = -0.01,
  maps = { 'Charging', 'Balanced low', 'Balanced high', 'Linear', 'Overtake', 'Top Speed', 'Hotlap' } }
local HYBRIDS = {
  rss_formula_hybrid_x_2026 = { aero = 'sm', inputFloor = 0,
    maps = { 'No deploy', 'Low', 'Balanced', 'High', 'Qualy', 'Override' } },
  f1_2026_amr26 = SP_MOD_2026, f1_2026_mac26 = SP_MOD_2026, f1_2026_mcl40 = SP_MOD_2026,
  f1_2026_r26 = SP_MOD_2026, f1_2026_rb22 = SP_MOD_2026, f1_2026_sf26 = SP_MOD_2026,
  f1_2026_w17 = SP_MOD_2026,
}
-- Script hybrids: a car whose own script keeps the energy ledger and moves the wings, and publishes both
-- through numbered script controller inputs. AC's own battery fields do not describe such a car, so its
-- profile names the inputs instead (`script`). The RSS Formula Hybrid 2026 was read in game on 2026-12-05
-- (a six-car race, one car on an autopilot in the player's slot and five AI):
--   soc            battery contents in MJ of a `windowMJ` window; AC's kersCharge refills under every
--                  braking on this car and is not its battery
--   wingF, wingR   Straight Mode actuators, 0 = closed, 1 = open (the wing angles followed them on every
--                  sample; the car has no native DRS component)
--   recovered      energy recovered this lap in MJ, against `rechargeLimit`, the lap's allowance (8.0 MJ in
--                  the race, 8.5 MJ on a lap with Overtake)
--   target         the selected Adaptive end-of-lap target in MJ; `targets` lists the six choices in the
--                  order of `maps`. AC's own program index stays at its default and is not read
--   overtake       0 = none, 1 = available for this lap, 2 = delivering
-- The deployment share is still AC's kersInput: the car's delivery controllers take the script's request
-- from an input and kersInput is their output (kersInput x 350 kW matched the car's own power input).
HYBRIDS.rss_formula_hybrid_2026 = { aero = 'sm', inputFloor = 0, lapEnergy = 'recharge',
  maps = { 'Target 3.00 MJ', 'Target 2.50 MJ', 'Target 2.00 MJ', 'Target 1.25 MJ', 'Target 0.25 MJ',
    'Target 0.10 MJ' },
  script = { soc = 3, windowMJ = 4, wingF = 6, wingR = 7, recovered = 12, rechargeLimit = 13, target = 66,
    targets = { 3.00, 2.50, 2.00, 1.25, 0.25, 0.10 }, overtake = 74 } }
M.HYBRIDS = HYBRIDS
-- A script hybrid's recovery is the direction of its own ledger: the battery gained more than
-- LEDGER_MIN_KW over the ledger's last step. A step is at least LEDGER_STEP_S long (AI cars write the
-- ledger ten times a second, the player's car every physics step), and the result expires LEDGER_HOLD_S
-- after the last change, so a full or idle battery is never shown as recovering.
local LEDGER_STEP_S, LEDGER_HOLD_S, LEDGER_MIN_KW = 0.1, 0.3, 5
-- A per-lap deployment limit above this is a car without one (the standard FA26 declares 99999 kJ).
local LAP_CAP_MAX_KJ = 50000
local VALID_FIELDS = { 'soc', 'boost', 'strategy', 'strategyName', 'strat', 'recovering',
  'deployInput', 'drsPresent', 'drsAvailable', 'drsActive', 'smActive', 'smAvailable',
  'wingF', 'wingR', 'esoc', 'kw', 'deploy', 'regen', 'regenLimit', 'cap', 'split', 'puMode',
  'latch', 'otActive', 'otPending', 'charge', 'pl', 'plp', 'engineRunning', 'pitLimiter',
  'lapUsedKJ', 'lapCapKJ', 'speed', 'rpm', 'gear', 'gas', 'brake' }
local BASIC_FIELDS = { speed = 'speedKmh', rpm = 'rpm', gear = 'gear', gas = 'gas', brake = 'brake' }
local DRS_FIELDS = { 'drsPresent', 'drsAvailable', 'drsActive' }
local PRO_FLAG_MASKS = { otActive = 1, otPending = 2, boost = 4, charge = 8, pl = 16,
  plp = 32, smActive = 256, wingF = 512, wingR = 1024, engineRunning = 2048, pitLimiter = 4096 }
local LATCH_HIGH = 8192   -- bit 13, free since v0.9.1: the Straight Mode latch's third bit

-- Evidence gates, not user settings. Enable only after an observed action/state comparison.
-- Native replay DRS flags are NOT history: AC's replay file keeps the open wing, but in CSP playback
-- drsActive stayed false and drsAvailable true on every sampled frame (FA25 CSP, standard FA26), so a
-- replay shows DRS only from this app's own recording.
-- Vanilla SM: native live transitions plus the rear wing observed opening after DRS in game,
-- 2026-09-13. This establishes drag reduction, not independent Pro front/rear actuators.
-- Recovery: observed battery rise under braking and positive SoC changes in sustained native
-- kersCharging samples. It is a recovery status, not a guarantee of positive net battery flow.
-- Deployment: the native ERS input (kersInput), the value this car's four delivery controllers
-- produce from throttle and speed. It is a requested share of the car's deployment, never a
-- measured power, and only values inside 0..1 are accepted. The diagnostics line reports it
-- beside the battery level so live samples can be compared against the charge they consume.
-- Native hybrids have their own gates, opened on in-game samples of those cars (two races on a 2026
-- Silverstone layout, September 2026: the RSS and then an SP Mod SF-26 driven, RSS and SP Mod AI):
--   hybridAero       the RSS's DRS changes the lift of both its rear and its front element, so it is shown
--                    as Straight Mode; in a race its availability rose at every zone start with no car
--                    within a second
--   hybridRecovery   the battery rose on 77-96 % of the samples flagged kersCharging
--   hybridDeploy     kersInput equals the selected program's throttle x speed x gear tables on steady
--                    samples (the game itself lowers it at an empty battery), and the battery fell on
--                    91-98 % of the samples where it was positive
--   hybridLapEnergy  kersCurrentKJ grew only while deploying (about 327 kW on the RSS, 83 kW on the SP Mod
--                    cars at a full request) and restarted every lap, against kersMaxKJ 9000 / 4000
-- Script hybrids (RSS Formula Hybrid 2026, Red Bull Ring, 2026-12-05):
--   scriptEnergy     over one-second windows the battery input changed by recovery minus deployment to
--                    within 0.01 MJ on both the player's slot and an AI car; the Straight Mode inputs
--                    matched the wing angles on 22,788 of 22,920 samples (the rest were mid-travel)
--   scriptOvertake   seen on AI cars only: the input rose to 1 at the detection line with a car inside one
--                    second, the next lap's recharge allowance was 8.5 MJ, and it read 2 above 292 km/h.
--                    The player's own Overtake button has not been pressed with this app running
M.validation = { vanillaSM = true, vanillaRecovery = true, vanillaDeploy = true,
  legacyReplayDRS = false, hybridAero = true, hybridRecovery = true, hybridDeploy = true,
  hybridLapEnergy = true, scriptEnergy = true, scriptOvertake = true }

local function finite(v)
  return type(v) == 'number' and v == v and v > -math.huge and v < math.huge
end
local function number(v, lo, hi)
  if finite(v) and (not lo or v >= lo) and (not hi or v <= hi) then return v end
  return nil
end
local function integer(v, lo, hi)
  if number(v, lo, hi) and v == math.floor(v) then return v end
  return nil
end
local function boolean(v)
  if type(v) == 'boolean' then return v end
  return nil
end
local function get(obj, key)
  if obj == nil then return nil end
  local ok, value = pcall(function() return obj[key] end)
  if ok then return value end
  return nil
end
local function invoke(fn, ...) return fn(...) end
local function call(fn, ...)
  -- ac.getCar is a callable table in CSP (it also provides .ordered/.leaderboard).
  -- Let pcall handle __call and failures instead of rejecting non-function callables.
  if fn == nil then return nil end
  local ok, value = pcall(invoke, fn, ...)
  if ok then return value end
  return nil
end
local function quantize(v, lo, hi)
  return math.floor(math.max(lo, math.min(hi, v)) + 0.5)
end
local function has(v, mask) return math.floor(v / mask) % 2 == 1 end
local function put(S, field, value)
  S[field], S.valid[field] = value, value ~= nil
end
local function clear(S)
  local valid, supported, candidate = S.valid or {}, S.supported or {}, S.candidate or {}
  for key in pairs(S) do S[key] = nil end
  for key in pairs(valid) do valid[key] = nil end
  for key in pairs(supported) do supported[key] = nil end
  for key in pairs(candidate) do candidate[key] = nil end
  S.valid, S.supported, S.candidate, S.full = valid, supported, candidate, false
  for _, field in ipairs(VALID_FIELDS) do valid[field] = false end
end
local function classify(id)
  if id == PRO_ID then return 'pro' end
  if id == VANILLA_ID then return 'vanilla' end
  if id ~= nil and HYBRIDS[id] then return 'hybrid' end
  return 'drs'
end
M.classify = classify
-- The program name a recorded index must match: the standard FA26's four, or the hybrid profile's own list.
local function contractName(kind, id, index)
  if not integer(index, 0, 15) then return nil end
  if kind == 'vanilla' then return STRATEGIES[index + 1] end
  if kind == 'hybrid' then return HYBRIDS[id].maps[index + 1] end
  return nil
end
-- A native hybrid's delivery request: its own closed-throttle offset reads as no request; anything else
-- outside 0..1 is rejected, never reinterpreted.
local function hybridShare(value, floor)
  if not finite(value) or value > 1 then return nil end
  if value >= 0 then return value end
  if value >= (floor or 0) - 1e-9 then return 0 end
  return nil
end

local PRO_NUMBERS = {
  esoc = 'kersChargeESOC', kw = 'rearMotorPowerKW', deploy = 'kersDeployMJ',
  regen = 'kersRegenMJ', regenLimit = 'kersRegenLimitMJ', cap = 'mgukMaxPower',
  split = 'deploymentSplit', puMode = 'puMode', latch = 'drsLatch',
}
local PRO_BOOLEANS = {
  otActive = 'isOvertakeActive', otPending = 'isOvertakeActivePending',
  boost = 'isHybridBoostActive', charge = 'isHybridAntiActive', pl = 'isPowerLimited',
  plp = 'isPowerLimitedPending', smActive = 'drsMode', engineRunning = 'isEngineRunning',
  pitLimiter = 'isPitLimiterActive',
}
local PRO_REQUIRED = { 'soc', 'esoc', 'kw', 'deploy', 'regen', 'regenLimit', 'cap',
  'strat', 'split', 'puMode', 'latch', 'otActive', 'otPending', 'boost', 'charge', 'pl',
  'plp', 'smActive', 'engineRunning', 'pitLimiter', 'wingF', 'wingR' }
-- Invalidation order only; the frozen ReplayStream layout below is unchanged.
local PRO_STREAM_FIELDS = { 'f26flags', 'f26soc', 'f26kw', 'f26deploy', 'f26regen', 'f26regenLimit',
  'f26esoc', 'f26cap', 'f26pack' }
local NATIVE_FIELDS = { 'f26n1owner', 'f26n1valid', 'f26n1state', 'f26n1soc', 'f26n1strategy' }
local NATIVE_BITS = { soc = 1, boost = 2, strategy = 4, recovering = 8,
  drsPresent = 16, drsAvailable = 32, drsActive = 64 }
-- 0.9.35 carries the native deployment share in the free high nibble of the strategy byte, and its
-- own validity with it: 0 = nothing recorded, 1-15 = share x 14 + 1. The array layout, the slot
-- count and every validity bit stay exactly as in schema 1, so recordings in both directions keep
-- the fields a reader knows: earlier versions validate this byte as 0-3 and simply lose the
-- strategy of a frame that carries a share, never the slot.
local DEPLOY_STEPS = 14
local NATIVE_STATE_BITS = { boost = 1, recovering = 2, drsPresent = 4,
  drsAvailable = 8, drsActive = 16 }
-- 0.9.42: a script hybrid's Overtake takes the last validity bit and two free state bits. Readers from
-- 0.9.40 on ignore bits they do not know; older ones never read these cars' slots at all.
local OVERTAKE_VALID, OVERTAKE_AVAILABLE, OVERTAKE_ACTIVE = 128, 32, 64
-- v1 schema: the high byte names the car family, the low byte is car slot + 1. The standard FA26 and
-- the exact FA25 CSP keep their own families. Since 0.9.39 every other car records its DRS subset under
-- the generic family, and only while it reports a DRS component (the Pro's adapter never reads native
-- DRS, so a Pro never qualifies); readers older than 0.9.39 know no generic family and leave those
-- slots unread. A native hybrid stays in the generic family and adds its energy fields to the same
-- slot (0.9.40): a 0.9.39 reader takes only the DRS bits from a generic slot, so it keeps showing the
-- recorded DRS of these cars, and the car ID already tells a newer reader which profile applies.
local GENERIC_BASE = 0xA000
local function ownerBase(id)
  if id == VANILLA_ID then return 0xA600 end
  if id == FA25_ID then return 0xA500 end
  if type(id) == 'string' and id ~= '' then return GENERIC_BASE end
end
-- Slots that should hold a native record: the two named families always, a generic car only while its
-- snapshot shows a DRS component, a native hybrid also while it shows its energy system. The raw
-- candidate is used, so a car whose physics is unavailable still counts; a car that could not be read at
-- all has an empty snapshot and never qualifies.
local function expectsNative(S, id)
  local base = ownerBase(id)
  if base ~= GENERIC_BASE then return base ~= nil end
  if S.candidate == nil then return false end
  return S.candidate.drsPresent == true or (HYBRIDS[id] ~= nil and S.candidate.kersPresent == true)
end

function M.new(ac, sim, cfg)
  local data = { classify = classify, MAX_CARS = MAX_CARS, REPLAY_DIVISOR = PRO_DIVISOR,
    NATIVE_DIVISOR = NATIVE_DIVISOR, NATIVE_BYTES = MAX_CARS * 6,
    validation = M.validation, recordedPro = 0, recordedVanilla = 0, recordedDRS = 0, recordedHybrid = 0,
    recordingGaps = { totalNativeEmpty = 0, lastNativeReason = 'none', lastNativeIndex = -1,
      totalProEmpty = 0, lastProReason = 'none', lastProIndex = -1 } }
  local can = { inputs = nil, carID = nil, count = 0, lastTry = -10, err = nil }
  data.can = can
  local function resetCAN()
    can.inputs, can.carID, can.count, can.lastTry, can.err = nil, nil, 0, -10, nil
  end
  if type(ac.onSessionStart) == 'function' then
    pcall(ac.onSessionStart, function()
      resetCAN()
      data.recordingGaps.totalNativeEmpty, data.recordingGaps.totalProEmpty = 0, 0
      data.recordingGaps.lastNativeReason, data.recordingGaps.lastNativeIndex = 'none', -1
      data.recordingGaps.lastProReason, data.recordingGaps.lastProIndex = 'none', -1
    end)
  end

  local function connectCAN(id)
    if id ~= PRO_ID then return false end
    if can.carID ~= id then resetCAN(); can.carID = id end
    if can.inputs then return true end
    local now = os.clock()
    if now >= can.lastTry and now - can.lastTry < 1 then return false end
    can.lastTry = now
    local raw = call(ac.load, id .. '_CAN')
    if type(raw) ~= 'string' or raw == '' then can.err = 'CAN map unavailable'; return false end
    local parsed = stringify and call(stringify.parse, raw)
    local st = type(parsed) == 'table' and (parsed.inputs and parsed or parsed[1])
    if type(st) ~= 'table' or type(st.inputs) ~= 'table' then
      can.err = 'CAN map has no valid inputs table'; return false
    end
    local inputs, count = {}, 0
    for name, field in pairs(st.inputs) do
      if type(name) == 'string' and type(field) == 'table' and integer(field[1], 0, 65535) then
        inputs[name], count = field, count + 1
      end
    end
    if count == 0 then can.err = 'CAN map has no valid channels'; return false end
    can.inputs, can.count, can.err = inputs, count, nil
    return true
  end
  local function rd(physics, field)
    local entry = can.inputs and can.inputs[field]
    if not entry then return nil end
    return number(get(get(physics, 'scriptControllerInputs'), entry[1]))
  end
  data.rd = rd -- Diagnostic access; caller must use only the exact Pro car and live physics.

  local function base(S, idx)
    clear(S)
    if not integer(idx, 0) then S.source = 'no car'; return nil end
    local car = call(ac.getCar, idx)
    if not car or get(car, 'isConnected') == false then S.source = 'no car'; return nil end
    local actualIndex = get(car, 'index')
    if actualIndex ~= nil and actualIndex ~= idx then S.source = 'car index mismatch'; return nil end
    S.index, S.carID = idx, call(ac.getCarID, idx)
    S.kind, S.fa26 = classify(S.carID), S.carID == PRO_ID or S.carID == VANILLA_ID
    if S.kind == 'hybrid' then
      local profile = HYBRIDS[S.carID]
      S.aero, S.lapEnergy = profile.aero, profile.lapEnergy or 'deploy'
      -- a script hybrid's recovery is the net direction of its battery, and it may have an Overtake Mode
      S.netRecovery = profile.script ~= nil
      S.overtake = profile.script ~= nil and profile.script.overtake ~= nil and M.validation.scriptOvertake
    end
    S.name = call(ac.getDriverName, idx) or ''
    for key, native in pairs(BASIC_FIELDS) do put(S, key, number(get(car, native))) end
    S.physicsAvailable = boolean(get(car, 'physicsAvailable'))
    if S.kind == 'pro' then
      put(S, 'wingF', boolean(get(car, 'extraH')))
      put(S, 'wingR', boolean(get(car, 'extraI')))
    end
    return car
  end

  local function nativeDRS(S, car, trusted)
    for _, field in ipairs(DRS_FIELDS) do
      S.candidate[field] = boolean(get(car, field))
      if trusted then put(S, field, S.candidate[field]) end
    end
    if trusted then
      S.supported.drsActive = S.drsPresent
      if S.drsPresent == false then
        put(S, 'drsAvailable', false); put(S, 'drsActive', false)
      elseif S.drsPresent ~= true then
        put(S, 'drsAvailable', nil); put(S, 'drsActive', nil)
      end
    end
  end
  local function vanillaSemantics(S)
    S.supported.otActive, S.supported.otPending = false, false
    S.otActive, S.otPending = false, false
    if M.validation.vanillaSM then
      put(S, 'smActive', S.drsActive)
      put(S, 'smAvailable', S.drsAvailable)
    end
  end
  -- A native hybrid has no Overtake Mode either. Its DRS is shown as Straight Mode only when the profile
  -- says the component moves both wings and that was seen in game; a rear-flap profile keeps its DRS fields.
  local function hybridSemantics(S)
    if S.overtake then
      S.supported.otActive, S.supported.otPending = true, true
    else
      S.supported.otActive, S.supported.otPending = false, false
      S.otActive, S.otPending = false, false
    end
    if S.aero == 'sm' and M.validation.hybridAero then
      put(S, 'smActive', S.drsActive)
      put(S, 'smAvailable', S.drsAvailable)
    end
  end

  -- AC's own ERS, as the standard FA26 and the native hybrids expose it. Only the evidence gates and the
  -- hybrids' extra fields differ between the two.
  local function readNativeEnergy(S, car, idx)
    local hybrid = S.kind == 'hybrid'
    local profile = hybrid and HYBRIDS[S.carID] or nil
    S.candidate.recovering = boolean(get(car, 'kersCharging'))
    if hybrid then S.candidate.kersPresent = boolean(get(car, 'kersPresent')) end
    if S.physicsAvailable ~= true then return end
    S.supported.soc = boolean(get(car, 'kersPresent'))
    S.supported.boost = boolean(get(car, 'kersHasButtonOverride'))
    if S.supported.soc == true then
      put(S, 'soc', number(get(car, 'kersCharge'), 0, 1))
      if (hybrid and M.validation.hybridRecovery) or (not hybrid and M.validation.vanillaRecovery) then
        put(S, 'recovering', S.candidate.recovering)
      end
      -- Deployment share requested by the car's delivery controller, not a measured power.
      if hybrid then
        if M.validation.hybridDeploy then
          put(S, 'deployInput', hybridShare(get(car, 'kersInput'), profile.inputFloor))
        end
      elseif M.validation.vanillaDeploy then
        put(S, 'deployInput', number(get(car, 'kersInput'), 0, 1))
      end
      -- The energy deployed this lap against the car's per-lap limit; a car without a limit has none.
      if hybrid and M.validation.hybridLapEnergy then
        local cap = number(get(car, 'kersMaxKJ'), 1, LAP_CAP_MAX_KJ)
        local used = number(get(car, 'kersCurrentKJ'), 0)
        if cap and used then put(S, 'lapCapKJ', cap); put(S, 'lapUsedKJ', used) end
      end
    end
    if S.supported.soc == true and S.supported.boost == true then
      put(S, 'boost', boolean(get(car, 'kersButtonPressed')))
    end
    local count = integer(get(car, 'mgukDeliveryCount'), 1, 256)
    local strategy = integer(get(car, 'mgukDelivery'), 0, count and count - 1 or -1)
    if strategy ~= nil then
      local name = call(ac.getMGUKDeliveryName, idx, strategy)
      if type(name) == 'string' and name ~= '' then
        put(S, 'strat', strategy + 1); put(S, 'strategy', strategy)
        put(S, 'strategyName', name)
      end
    end
  end

  -- A script hybrid's energy system and Straight Mode, read from its script controller inputs. The inputs
  -- are all zero until the car's script runs, so nothing is trusted before the lap's recharge allowance is
  -- published. The Straight Mode takes the place of the DRS component in the snapshot and in the record:
  -- present, active while either wing is open, and with no availability, which the car does not publish.
  local ledgers = {}
  local function ledgerRising(idx, mj)
    local now = type(sim.time) == 'number' and sim.time / 1000 or nil
    if not now then return nil end
    local ledger = ledgers[idx]
    if not ledger or now < ledger.t then
      ledgers[idx] = { mj = mj, t = now, rising = false }
      return false
    end
    local dt = now - ledger.t
    if mj ~= ledger.mj and dt >= LEDGER_STEP_S - 1e-6 then
      ledger.rising = (mj - ledger.mj) / dt * 1000 > LEDGER_MIN_KW
      ledger.mj, ledger.t = mj, now
    elseif dt > LEDGER_HOLD_S then
      ledger.rising, ledger.mj, ledger.t = false, mj, now
    end
    return ledger.rising
  end
  local function readScriptEnergy(S, car, idx, profile)
    local map = profile.script
    S.candidate.recovering = boolean(get(car, 'kersCharging'))
    S.candidate.kersPresent = boolean(get(car, 'kersPresent'))
    if S.physicsAvailable ~= true or not M.validation.scriptEnergy then return end
    local inputs = get(call(ac.getCarPhysics, idx), 'scriptControllerInputs')
    local function input(index) return number(get(inputs, index)) end
    local limit = number(input(map.rechargeLimit), 0.5, 50)
    if not limit then return end
    S.supported.soc, S.supported.boost = true, false
    local mj = number(input(map.soc), 0, map.windowMJ * 1.01)
    put(S, 'soc', mj and math.min(mj / map.windowMJ, 1))
    if mj then put(S, 'recovering', ledgerRising(idx, mj)) end
    if M.validation.hybridDeploy then
      put(S, 'deployInput', hybridShare(get(car, 'kersInput'), profile.inputFloor))
    end
    local recovered = number(input(map.recovered), 0, 50)
    if recovered then put(S, 'lapCapKJ', limit * 1000); put(S, 'lapUsedKJ', recovered * 1000) end
    local target = input(map.target)
    for index, value in ipairs(map.targets) do
      if target and math.abs(target - value) < 0.005 then
        put(S, 'strategy', index - 1); put(S, 'strat', index)
        put(S, 'strategyName', profile.maps[index])
      end
    end
    local front, rear = input(map.wingF), input(map.wingR)
    if front and rear then
      S.candidate.drsPresent, S.supported.drsActive = true, true
      put(S, 'drsPresent', true)
      put(S, 'drsActive', front > 0.5 or rear > 0.5)
    end
    if S.overtake then
      local state = integer(input(map.overtake), 0, 2)
      if state then put(S, 'otPending', state == 1); put(S, 'otActive', state == 2) end
    end
  end

  function data.readLive(S, idx)
    local car = base(S, idx)
    if not car then return false end
    if S.kind == 'drs' then
      nativeDRS(S, car, S.physicsAvailable == true)
      S.source = S.valid.drsActive and 'live: native DRS' or 'live: DRS unavailable'
      return true
    end
    if S.kind == 'vanilla' then
      nativeDRS(S, car, S.physicsAvailable == true)
      readNativeEnergy(S, car, idx)
      vanillaSemantics(S)
      S.source = 'live: native FA26'
      return true
    end
    if S.kind == 'hybrid' then
      local profile = HYBRIDS[S.carID]
      if profile.script then
        readScriptEnergy(S, car, idx, profile)
        hybridSemantics(S)
        S.source = S.physicsAvailable ~= true and 'live: script hybrid, physics unavailable'
          or (S.valid.soc and 'live: script hybrid' or 'live: waiting for the car script')
        return true
      end
      nativeDRS(S, car, S.physicsAvailable == true)
      readNativeEnergy(S, car, idx)
      hybridSemantics(S)
      S.source = S.physicsAvailable == true and 'live: native hybrid' or 'live: native hybrid, physics unavailable'
      return true
    end
    S.source = 'live: waiting for Pro CAN'
    if S.physicsAvailable ~= true or not connectCAN(S.carID) then return true end
    local physics = call(ac.getCarPhysics, idx)
    if not physics then S.source = 'live: Pro physics unavailable'; return true end
    put(S, 'soc', number(get(car, 'kersCharge'), 0, 1))
    local strategy = integer(get(car, 'mgukDelivery'), 0, 15)
    put(S, 'strat', strategy and strategy + 1)
    for key, channel in pairs(PRO_NUMBERS) do put(S, key, rd(physics, channel)) end
    -- 0 off, 1 available, 2 pre-latched, 3 available inside the zone, 4 Straight Mode engaged
    -- (the car's own audio script reads 4 as SLM). Values 0-7 are carried; 4 and above need the
    -- flag word's third latch bit, added in 0.9.37.
    put(S, 'latch', integer(S.latch, 0, 7))
    put(S, 'split', integer(S.split, 0, 31))
    put(S, 'puMode', integer(S.puMode, 0, 15))
    for key, channel in pairs(PRO_BOOLEANS) do
      local value = rd(physics, channel)
      if value ~= nil then put(S, key, value > 0.5) end
    end
    S.full, S.source = true, 'live: Pro CAN, car ' .. idx
    return true
  end

  -- Do not change these field names, types, arrays or divisor: v0.9.1 stream identity.
  do
    local ok, result = pcall(function()
      return ac.ReplayStream({
        f26soc = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26kw = ac.StructItem.array(ac.StructItem.int8(), MAX_CARS),
        f26deploy = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26regen = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26regenLimit = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26esoc = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26cap = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26flags = ac.StructItem.array(ac.StructItem.uint16(), MAX_CARS),
        f26pack = ac.StructItem.array(ac.StructItem.uint16(), MAX_CARS),
      }, nil, PRO_DIVISOR)
    end)
    if ok then data.RS = result else data.rsErr = tostring(result) end
    if not data.RS and not data.rsErr then data.rsErr = 'stream absent' end
  end
  -- Raw integer StructItems have no replayType in CSP's official struct builder: they
  -- are excluded from its interpolation map. Do not replace with float/unorm fields.
  do
    local ok, result = pcall(function()
      return ac.ReplayStream({
        f26n1owner = ac.StructItem.array(ac.StructItem.uint16(), MAX_CARS),
        f26n1valid = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26n1state = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26n1soc = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
        f26n1strategy = ac.StructItem.array(ac.StructItem.uint8(), MAX_CARS),
      }, nil, NATIVE_DIVISOR)
    end)
    if ok then data.VRS = result else data.vrsErr = tostring(result) end
    if not data.VRS and not data.vrsErr then data.vrsErr = 'stream absent' end
  end

  local function clearSlot(stream, fields, i)
    if stream then for _, field in ipairs(fields) do stream[field][i] = 0 end end
  end
  local function clearStreams()
    for i = 0, MAX_CARS - 1 do
      clearSlot(data.RS, PRO_STREAM_FIELDS, i)
      clearSlot(data.VRS, NATIVE_FIELDS, i)
    end
  end
  -- Latch bits 0-1 stay in bits 6-7 where v0.9.1 put them; bit 2 goes to the free bit 13, so a
  -- reader older than 0.9.37 sees 4-7 as 0-3 and every other field of the frame still restores.
  local function packPro(S)
    local f = 0x8000 + (S.latch % 4) * 64 + (S.latch >= 4 and LATCH_HIGH or 0)
    for field, mask in pairs(PRO_FLAG_MASKS) do if S[field] then f = f + mask end end
    return f
  end
  local function recordPro(S, i)
    -- The old stream has no per-field validity, so one missing field costs the whole frame. Name it:
    -- a silently skipped frame is invisible in the replay until someone watches that stretch.
    for _, field in ipairs(PRO_REQUIRED) do
      if not S.valid[field] then
        local gaps = data.recordingGaps
        gaps.totalProEmpty, gaps.lastProReason, gaps.lastProIndex = gaps.totalProEmpty + 1, field, i
        return false
      end
    end
    local r = data.RS
    r.f26soc[i] = quantize(S.soc * 250, 0, 255)
    r.f26kw[i] = quantize(S.kw / 3, -128, 127)
    r.f26deploy[i] = quantize(S.deploy * 20, 0, 255)
    r.f26regen[i] = quantize(S.regen * 20, 0, 255)
    r.f26regenLimit[i] = quantize(S.regenLimit * 20, 0, 255)
    r.f26esoc[i] = quantize(S.esoc * 10, 0, 255)
    r.f26cap[i] = quantize(S.cap / 2, 0, 255)
    r.f26pack[i] = S.strat - 1 + S.split * 16 + S.puMode * 512
    r.f26flags[i] = packPro(S)
    return true
  end
  local function recordNative(S, i)
    local base = ownerBase(S.carID)
    -- A generic car holds nothing worth keeping without a DRS component; a native hybrid still has its
    -- energy system.
    if base == GENERIC_BASE and S.drsPresent ~= true and S.kind ~= 'hybrid' then return false end
    local r, valid, state = data.VRS, 0, 0
    for field, mask in pairs(NATIVE_BITS) do
      local trusted = S.valid[field] == true
      if S.kind == 'vanilla' and (field == 'drsActive' or field == 'drsAvailable')
          and not M.validation.vanillaSM then trusted = false end
      if field == 'strategy' then
        -- Index alone is not a stable meaning; record only a name from the car's verified contract:
        -- the standard FA26's four, or the hybrid profile's own list.
        trusted = trusted and contractName(S.kind, S.carID, S.strategy) == S.strategyName
      end
      if trusted then
        valid = valid + mask
        if NATIVE_STATE_BITS[field] and S[field] then state = state + NATIVE_STATE_BITS[field] end
      end
    end
    if S.overtake and S.valid.otActive == true and S.valid.otPending == true then
      valid = valid + OVERTAKE_VALID
      state = state + (S.otPending and OVERTAKE_AVAILABLE or 0) + (S.otActive and OVERTAKE_ACTIVE or 0)
    end
    if valid == 0 then return false end
    local owner = base + i + 1
    -- Construct this sample before touching the shared replay buffer. A valid-to-valid
    -- refresh must not publish a temporary empty slot while native APIs are being read.
    local soc = has(valid, NATIVE_BITS.soc) and quantize(S.soc * 250, 0, 250) or 0
    local strategy = has(valid, NATIVE_BITS.strategy) and S.strategy or 0
    -- Only the standard FA26 and the native hybrids have a delivery controller; no other family writes
    -- this nibble.
    local deploy = ((S.kind == 'vanilla' or S.kind == 'hybrid') and S.valid.deployInput == true)
      and (quantize(S.deployInput * DEPLOY_STEPS, 0, DEPLOY_STEPS) + 1) or 0
    local previousValid = r.f26n1owner[i] == owner and r.f26n1valid[i] or 0
    local retainedValid = 0
    for _, mask in pairs(NATIVE_BITS) do
      if has(valid, mask) and has(previousValid, mask) then retainedValid = retainedValid + mask end
    end
    if has(valid, OVERTAKE_VALID) and has(previousValid, OVERTAKE_VALID) then
      retainedValid = retainedValid + OVERTAKE_VALID
    end
    -- Revoke fields that have genuinely become invalid before clearing their payload.
    -- The full-valid path keeps its valid mask throughout publication.
    if r.f26n1owner[i] ~= owner or retainedValid ~= previousValid then r.f26n1valid[i] = retainedValid end
    r.f26n1soc[i] = soc
    r.f26n1strategy[i] = strategy + deploy * 16
    r.f26n1state[i] = state
    r.f26n1valid[i] = valid
    r.f26n1owner[i] = owner
    return true
  end
  local recordSnap = {}
  function data.recordAll()
    data.recordedPro, data.recordedVanilla, data.recordedDRS, data.recordedHybrid = 0, 0, 0, 0
    -- During replay these are CSP-owned read buffers: never clear or write them.
    if sim.isReplayActive then return 0 end
    if not cfg.recordReplay then clearStreams(); return 0 end
    local count = integer(sim.carsCount, 0) or 0
    for i = 0, MAX_CARS - 1 do
      local wrotePro, wroteNative = false, false
      local readable = i < count and data.readLive(recordSnap, i)
      if readable then
        if recordSnap.kind == 'pro' and data.RS and recordSnap.full and recordPro(recordSnap, i) then
          data.recordedPro, wrotePro = data.recordedPro + 1, true
        elseif ownerBase(recordSnap.carID) and data.VRS and recordNative(recordSnap, i) then
          wroteNative = true
          if recordSnap.kind == 'vanilla' then data.recordedVanilla = data.recordedVanilla + 1
          elseif recordSnap.kind == 'hybrid' then data.recordedHybrid = data.recordedHybrid + 1
          else data.recordedDRS = data.recordedDRS + 1 end
        end
      end
      -- Only genuinely absent/invalid/inapplicable slots are cleared. This is not a
      -- hold-last-value fallback: an invalid current snapshot is discarded this update.
      if not wrotePro then clearSlot(data.RS, PRO_STREAM_FIELDS, i) end
      if not wroteNative then clearSlot(data.VRS, NATIVE_FIELDS, i) end
      if i < count and not wroteNative then
        local id = recordSnap.carID or call(ac.getCarID, i)
        if expectsNative(recordSnap, id) then
          local gaps = data.recordingGaps
          gaps.totalNativeEmpty, gaps.lastNativeIndex = gaps.totalNativeEmpty + 1, i
          if not data.VRS then gaps.lastNativeReason = 'native stream unavailable'
          elseif not readable then gaps.lastNativeReason = recordSnap.source or 'car unavailable'
          elseif recordSnap.physicsAvailable ~= true then gaps.lastNativeReason = 'physics unavailable'
          else gaps.lastNativeReason = 'no valid native fields' end
        end
      end
    end
    return data.recordedPro + data.recordedVanilla + data.recordedDRS + data.recordedHybrid
  end

  local function replayPro(S, idx)
    local r = data.RS
    if not r or idx >= MAX_CARS then return false end
    local f = integer(r.f26flags[idx], 0, 65535)
    if not f or not has(f, 0x8000) then return false end
    local p = integer(r.f26pack[idx], 0, 65535)
    if not p then return false end
    local numbers = { soc = { 'f26soc', 1 / 250 }, kw = { 'f26kw', 3 },
      deploy = { 'f26deploy', 1 / 20 }, regen = { 'f26regen', 1 / 20 },
      regenLimit = { 'f26regenLimit', 1 / 20 }, esoc = { 'f26esoc', 1 / 10 }, cap = { 'f26cap', 2 } }
    for field, encoding in pairs(numbers) do
      local value = number(r[encoding[1]][idx])
      put(S, field, value and value * encoding[2])
    end
    put(S, 'strat', p % 16 + 1); put(S, 'split', math.floor(p / 16) % 32)
    put(S, 'puMode', math.floor(p / 512) % 16)
    put(S, 'latch', math.floor(f / 64) % 4 + (has(f, LATCH_HIGH) and 4 or 0))
    -- Recorded false is authoritative: never OR it with a possibly stale native switch.
    for field, mask in pairs(PRO_FLAG_MASKS) do put(S, field, has(f, mask)) end
    S.full, S.source = true, 'replay: Pro app stream, car ' .. idx
    return true
  end
  local function replayNative(S, idx)
    local r = data.VRS
    local owner = ownerBase(S.carID)
    if not r or not owner or idx >= MAX_CARS or r.f26n1owner[idx] ~= owner + idx + 1 then return false end
    -- Whole-byte ranges: a bit this version does not know is ignored, never a reason to drop a slot.
    local valid = integer(r.f26n1valid[idx], 0, 255)
    local state = integer(r.f26n1state[idx], 0, 255)
    if not valid or not state then return false end
    -- The energy fields belong to the standard FA26 and the native hybrids only: any other car reads the
    -- DRS subset of its slot, whatever else a newer writer put there.
    local hybrid = S.kind == 'hybrid'
    local energy = S.kind == 'vanilla' or hybrid
    for field, mask in pairs(NATIVE_STATE_BITS) do
      if (energy or field == 'drsPresent' or field == 'drsAvailable' or field == 'drsActive')
          and has(valid, NATIVE_BITS[field]) then put(S, field, has(state, mask)) end
    end
    if hybrid then
      if not M.validation.hybridRecovery then put(S, 'recovering', nil) end
    elseif not M.validation.vanillaRecovery then put(S, 'recovering', nil) end
    if energy and has(valid, NATIVE_BITS.soc) then
      local soc = integer(r.f26n1soc[idx], 0, 250)
      put(S, 'soc', soc and soc / 250)
    end
    if energy then
      -- One byte, two fields: the strategy index in bits 0-3, the deployment share in bits 4-7.
      local packed = integer(r.f26n1strategy[idx], 0, 255)
      local deploy = packed and math.floor(packed / 16)
      local deployGate = hybrid and M.validation.hybridDeploy or (not hybrid and M.validation.vanillaDeploy)
      if deploy and deploy > 0 and deployGate then
        put(S, 'deployInput', (deploy - 1) / DEPLOY_STEPS)
      end
      if packed and has(valid, NATIVE_BITS.strategy) then
        local strategy = packed % 16
        local name = contractName(S.kind, S.carID, strategy)
        if name then
          put(S, 'strategy', strategy); put(S, 'strat', strategy + 1)
          put(S, 'strategyName', name)
        end
      end
    end
    if energy then
      -- a script hybrid has no manual override button on AC's own ERS
      S.supported.soc, S.supported.boost = true, not (hybrid and HYBRIDS[S.carID].script ~= nil)
    end
    if S.overtake and has(valid, OVERTAKE_VALID) then
      put(S, 'otPending', has(state, OVERTAKE_AVAILABLE)); put(S, 'otActive', has(state, OVERTAKE_ACTIVE))
    end
    S.supported.drsActive = S.drsPresent
    S.source = 'replay: native app stream, car ' .. idx
    return true
  end
  function data.readReplay(S, idx)
    local car = base(S, idx)
    if not car then return false end
    if S.kind == 'pro' then
      if not replayPro(S, idx) then S.source = 'replay: Pro native wings only; no app data' end
    elseif S.kind == 'vanilla' then
      nativeDRS(S, car, false)
      S.candidate.recovering = boolean(get(car, 'kersCharging'))
      if not replayNative(S, idx) then S.source = 'replay: native FA26 history unavailable' end
      vanillaSemantics(S)
    elseif S.kind == 'hybrid' then
      -- As on the standard FA26: playback's own DRS and energy values are not history, only the record is.
      nativeDRS(S, car, false)
      S.candidate.recovering = boolean(get(car, 'kersCharging'))
      if not replayNative(S, idx) then S.source = 'replay: native hybrid history unavailable' end
      hybridSemantics(S)
    else
      nativeDRS(S, car, M.validation.legacyReplayDRS and S.physicsAvailable == true)
      if not replayNative(S, idx) then
        S.source = S.valid.drsActive and 'replay: native DRS' or 'replay: DRS history unavailable'
      end
    end
    return true
  end
  return data
end

return M
