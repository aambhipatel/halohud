-- CSP has a race-start signal but no dedicated green-flag enum.
local M={}
local CLEAR_SECONDS=3

function M.update(state,sim,car,dt)
  if not car or sim.raceSessionType~=ac.SessionType.Race or sim.isSessionStarted==false
      or sim.isReplayActive or sim.isReplayOnlyMode or car.isRaceFinished then
    state.flag,state.flagTime,state.clearTime=nil,0,0
    return
  end
  if state.flagSession~=sim.currentSessionIndex then
    state.flagSession=sim.currentSessionIndex
    state.flag,state.clearTime=nil,0
  end
  local elapsed=sim.isPaused and 0 or math.max(0,dt)
  local signal=sim.raceFlagType
  local nextFlag
  if signal==ac.FlagType.Caution then
    nextFlag='yellow'
    state.clearTime=CLEAR_SECONDS
  elseif signal==ac.FlagType.Start then
    nextFlag='green'
    state.clearTime=0
  elseif signal==ac.FlagType.None and state.clearTime>0 then
    if state.flag=='green' then state.clearTime=state.clearTime-elapsed end
    if state.clearTime>0 then nextFlag='green' end
  else
    state.clearTime=0
  end
  if nextFlag and nextFlag==state.flag then state.flagTime=state.flagTime+elapsed
  else state.flagTime=0 end
  state.flag=nextFlag
end

return M
