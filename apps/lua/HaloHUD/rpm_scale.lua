-- One scale for the curved bar, tick positions and red warning.
local M={}

function M.valid(value)
  return type(value)=='number' and value>=1000 and value<=30000
end

function M.select(profile,live,engine,configured,fallback)
  if profile then
    if M.valid(profile.rpmMax) then return profile.rpmMax,'profile RPM_MAX' end
    if M.valid(profile.revLimit) then return profile.revLimit,'profile REV_LIMIT_RPM' end
    if not profile.live then live,engine=nil,nil end
  end
  if M.valid(live) then return live,'car.rpmLimiter' end
  if M.valid(engine) then return engine,'engine.ini LIMITER' end
  if M.valid(configured) then return configured,'HUD REV_LIMIT_RPM' end
  return fallback,'HUD RPM_MAX'
end

function M.fraction(rpm,limit)
  return math.max(0,math.min(1,rpm/limit))
end

-- Aim for five major intervals. Always label the exact endpoint and
-- omit the preceding major label if it would crowd the endpoint.
local steps={200,250,300,400,500,600,750,1000,1250,1500,2000,2500,3000,4000,5000,6000}
function M.ticks(limit)
  local step=steps[1]
  for _,candidate in ipairs(steps) do
    if math.abs(limit/candidate-5)<math.abs(limit/step-5) then step=candidate end
  end
  local ticks={}
  for i=0,math.ceil(limit*3/step)-1 do
    local value=i*step/3
    if limit-value>step/5 then
      local label=i%3==0 and limit-value>=step*.75 and string.format('%g',value/1000) or nil
      ticks[#ticks+1]={fraction=value/limit,label=label}
    end
  end
  ticks[#ticks+1]={fraction=1,label=string.format('%g',limit/1000)}
  return ticks
end

return M
