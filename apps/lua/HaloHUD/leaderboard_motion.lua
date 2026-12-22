-- Approved vertical leaderboard spring. State persists independently of draw caches.
local M={}
function M.new() return {ready=false,p={x=30.5,v=0},o={x=-49,v=0},a={x=1,v=0},opponent={position='--',name='UNAVAILABLE'}} end
local function ease(u)
  u=math.min(1,math.max(0,u))
  return u*u*(3-2*u)
end

-- Milliseconds on the preview timeline at the default 450 ms setting.
local function animatePass(s,dt)
  local pass=s.passed
  pass.elapsed=pass.elapsed+dt
  local ms=pass.elapsed
  local up=ease(ms/400)
  local back=ease((ms-1160)/390)
  local y=pass.start+(-45.5-pass.start)*up+76*back
  s.p.v=dt>0 and (y-s.p.x)*1000/dt or s.p.v
  s.p.x=y
  pass.playerPosition=up<.5 and pass.from or tostring(s.rank)
  pass.position=up<.5 and pass.original or tostring(s.rank+1)
  pass.y=-49+76*up+40*back
  pass.fade=(1-back)*(1-.94*math.sin(math.pi*up))*math.min(1,math.abs(pass.y-y)/38)
  pass.entry=ease((ms-180)/200)
  pass.alpha=pass.entry*(1-ease((ms-1760)/300))
  -- Keep the incoming driver's glyphs inside the curved top rim.
  s.o.x=-49-28*(1-back)
  s.o.v=0
  s.a.x=ease((back-.2)/.8);s.a.v=0
  s.opponentAlpha=s.a.x
  if ms>=2060 then s.passed=nil end
end

-- Reveal the car behind, then let it climb past the player. When losing
-- the lead the player is already on top, so start directly with the swap.
local function animateLoss(s,dt)
  local loss=s.loss
  loss.elapsed=loss.elapsed+dt
  local ms=loss.elapsed
  local setup=ease(ms/300)
  local down=ease((ms-300)/400)
  local top=math.min(-45.5,loss.start)
  local y=loss.start+(top-loss.start)*setup+(30.5-top)*down
  s.p.v=dt>0 and (y-s.p.x)*1000/dt or s.p.v
  s.p.x=y
  loss.playerPosition=down<.5 and loss.from or tostring(s.rank)
  loss.rivalPosition=down<.5 and tostring(s.rank) or s.opponent.position
  loss.y=-49-26*setup
  loss.fade=loss.initialAlpha*(1-ease(setup*1.5))
  loss.entry=ease((ms-480)/200)
  loss.alpha=loss.entry*(1-ease((ms-1760)/300))
  s.o.x=30.5-79.5*down+17*(1-setup)
  s.o.v=0
  s.a.x=ease((setup-.3)/.7);s.a.v=0
  -- Fade the other name before it crosses the highlighted row's border.
  s.opponentAlpha=s.a.x*ease((math.abs(s.o.x-y)-40)/28)
  if ms>=2060 then s.loss=nil end
end

function M.update(s,t,dt,duration)
  local p=t.solo and -11.5 or t.leaderFirst and -53.5 or 30.5
  local o=t.leaderFirst and 30.5 or -49
  local a=t.solo and 0 or 1
  local layout=t.solo and 'solo' or t.leaderFirst and 'leading' or 'following'
  local rank=tonumber(t.player and t.player.position)
  local opponent=t.ahead.position..'|'..t.ahead.name
  local w=7000/math.max(200,math.min(900,duration or 450))
  if s.loss and (layout~='following' or not rank or rank<s.rank) then s.loss=nil end
  if layout=='following' and s.layout~='solo' and rank and s.rank and rank>s.rank then
    local direct=s.layout=='leading' or s.p.x<=-45.5
    s.loss={name=s.opponent.name,position=s.opponent.position,
      initialAlpha=(direct or s.passed) and 0 or s.opponentAlpha,
      from=tostring(s.rank),start=s.p.x,elapsed=direct and 300 or 0,
      gain=(s.loss and s.loss.gain or 0)+s.rank-rank}
  end
  if s.passed and (layout~=s.layout or not rank or rank>s.rank) then
    -- Resume the normal layout spring from the visible player position.
    s.passed=nil
    s.o.x=-49;s.o.v=0
  end
  if s.ready and layout==s.layout and not t.solo then
    local changed=rank and s.rank and rank~=s.rank
    if changed and layout=='following' and rank>1 and rank<s.rank then
      local previous=s.passed
      -- A second gain during the hold updates the lower row in place.
      local holding=previous and previous.elapsed>=400 and previous.elapsed<=1160
      s.passed={name=s.opponent.name,original=s.opponent.position,
        from=tostring(s.rank),start=s.p.x,elapsed=holding and 400 or 0,
        gain=(previous and previous.gain or 0)+s.rank-rank}
    elseif changed and not s.loss then
      s.passed=nil
      local impulse=(rank<s.rank and -600 or 340)*450*w/7000
      s.p.v=math.max(-600,math.min(340,s.p.v+impulse))
      s.o.v=math.max(-600,math.min(340,s.o.v+impulse))
    end
    if opponent~=s.opponentKey then
      if not changed then s.o.v=-27*w end
      s.a.x=0;s.a.v=0 -- reveal the updated comparison driver legibly
    end
  end
  s.layout=layout;s.rank=rank;s.opponentKey=opponent
  if not t.solo then s.opponent.position=t.ahead.position;s.opponent.name=t.ahead.name end
  dt=type(dt)=='number' and dt==dt and math.max(0,math.min(.05,dt)) or 0
  if s.passed then
    animatePass(s,dt*w*450/7)
    return s
  elseif s.loss then
    animateLoss(s,dt*w*450/7)
    return s
  end
  for key,target in pairs({p=p,o=o,a=a}) do
    local axis=s[key]
    if not s.ready then axis.x=target;axis.v=0 end
    local d=axis.x-target;local b=axis.v+w*d;local decay=math.exp(-w*dt)
    axis.x=target+(d+b*dt)*decay;axis.v=(axis.v-w*b*dt)*decay
    if math.abs(axis.x-target)<.0001 and math.abs(axis.v)<.002 then axis.x=target;axis.v=0 end
  end
  s.ready=true
  s.opponentAlpha=math.max(0,math.min(1,s.a.x))*math.min(1,math.abs(s.o.x-s.p.x)/55)
  return s
end
return M
