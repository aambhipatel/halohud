-- CSP has a race-start signal but no dedicated green-flag enum.
local M={}
local GREEN_SECONDS=5

function M.update(state,sim,car,dt)
  if not car or sim.raceSessionType~=ac.SessionType.Race or sim.isSessionStarted==false
      or sim.isReplayActive or sim.isReplayOnlyMode or car.isRaceFinished then
    state.flag,state.flagTime,state.previousSignal=nil,0,nil
    return
  end
  if state.flagSession~=sim.currentSessionIndex then
    state.flagSession=sim.currentSessionIndex
    state.flag,state.previousSignal=nil,nil
  end
  local elapsed=sim.isPaused and 0 or math.max(0,dt)
  local signal=sim.raceFlagType
  local previous=state.previousSignal
  state.previousSignal=signal
  local nextFlag
  if signal==ac.FlagType.Caution then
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
