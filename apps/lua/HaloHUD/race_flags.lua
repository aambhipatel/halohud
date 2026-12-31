-- CSP has a race-start signal but no dedicated green-flag enum.
local Telemetry=require('telemetry')
local M={}
local GREEN_SECONDS=5
local FINISH_SECONDS=5

local function blueDriver(state,sim)
  local index=sim.raceFlagCause
  if type(index)~='number' or index<1 or index>=sim.carsCount or index%1~=0 then return end
  local other=ac.getCar(index)
  if not other or other.isConnected==false then return end
  local name=other:driverName()
  if type(name)~='string' then return end
  if name==state.flagDriverRaw then return state.flagDriver end
  state.flagDriverRaw=name
  local normalized=Telemetry.normalizeName(name):gsub('%s+',' ')
  if normalized~='' then return normalized end
end

function M.update(state,sim,car,dt)
  if not car or sim.raceSessionType~=ac.SessionType.Race or sim.isSessionStarted==false
      or sim.isReplayActive or sim.isReplayOnlyMode then
    state.flag,state.flagTime,state.previousSignal=nil,0,nil
    state.finishSeen=false
    state.flagDriver,state.flagDriverRaw=nil,nil
    return
  end
  if state.flagSession~=sim.currentSessionIndex then
    state.flagSession=sim.currentSessionIndex
    state.flag,state.previousSignal=nil,nil
    state.finishSeen=false
  end
  local elapsed=sim.isPaused and 0 or math.max(0,dt)
  local signal=sim.raceFlagType
  local previous=state.previousSignal
  state.previousSignal=signal
  local nextFlag
  -- A finish can be a brief flag or a persistent car state. Play it once
  -- per race, even if the game reports the two signals on different frames.
  if signal~=ac.FlagType.FasterCar or state.finishSeen or car.isRaceFinished then
    state.flagDriver,state.flagDriverRaw=nil,nil
  end
  if state.finishSeen or signal==ac.FlagType.Finished or car.isRaceFinished then
    if not state.finishSeen or (state.flag=='checkered' and state.flagTime+elapsed<FINISH_SECONDS) then
      nextFlag='checkered'
    end
    state.finishSeen=true
  elseif signal==ac.FlagType.FasterCar then
    nextFlag='blue'
    state.flagDriver=blueDriver(state,sim)
    if not state.flagDriver then state.flagDriverRaw=nil end
  elseif signal==ac.FlagType.Caution then
    nextFlag='yellow'
  elseif signal==ac.FlagType.Start or signal==ac.FlagType.None then
    -- Start can remain set for the entire race. Only a new edge starts a cue.
    if (signal==ac.FlagType.Start and previous~=signal)
        or (signal==ac.FlagType.None and previous==ac.FlagType.Caution) then
      nextFlag='green'
    elseif state.flag=='green' and state.flagTime+elapsed<GREEN_SECONDS then
      nextFlag='green'
    end
  end
  if nextFlag and nextFlag==state.flag then state.flagTime=state.flagTime+elapsed
  else state.flagTime=0 end
  state.flag=nextFlag
end

return M
