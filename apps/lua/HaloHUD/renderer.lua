-- Single drawing API: CSP 0.2.0 ui.drawImageQuad(). All static and dynamic
-- geometry uses the same projection, so moving CURVE never separates the labels.
local glyphs = require('glyphs')
local Aero = require('aero')
local RPM = require('rpm_scale')
local M = {}
local whiteTexture = 'assets/white.png'
local PEDAL_SEGMENTS = 16 -- fit denser bars in the existing module envelope
local themes = {
  TEAL = {accent={47,224,208}, secondary={159,184,200}, blue={30,123,255}, green={43,227,122}},
  ICE = {accent={58,184,232}, secondary={169,198,219}, blue={30,123,255}, green={80,240,183}},
  AMBER = {accent={255,194,71}, secondary={215,192,153}, blue={30,123,255}, green={43,227,122}}
}
local function rgba(c,a) return rgbm(c[1]/255,c[2]/255,c[3]/255,a or 1) end

function M.validViewport(width,height)
  -- The fit reserves 16 UI pixels at each edge. Smaller viewports cannot fit.
  return type(width)=='number' and width>32 and width<math.huge
    and type(height)=='number' and height>32 and height<math.huge
end

function M.new(cfg, width, height, previewX, previewY)
  if not M.validViewport(width,height) then return nil end
  local self={cfg=cfg, static={}, textCache={}, cacheCount=0, quads=0}
  local theme=themes[cfg.theme] or themes.TEAL
  local opacity=cfg.opacity
  local left,center,right=cfg.showLeft~=false,cfg.showCenter~=false,cfg.showRight~=false
  self.visible=left or center or right or cfg.outerArc
  self.c={accent=rgba(theme.accent,opacity), dim=rgba(theme.secondary,opacity),
    blue=rgba(theme.blue,opacity), green=rgba(theme.green,opacity),
    white=rgba({255,255,255},opacity), glass=rgba({255,255,255},opacity),
    inactive=rgba({52,79,91},opacity*.7), brake=rgba({255,64,56},opacity),
    black=rgba({6,24,43},opacity), glow=rgba({124,255,176},opacity*.3)}
  local ds,ms,ls,rs=cfg.dialScale or 1,cfg.moduleScale or 1,cfg.leftScale or 1,cfg.rightScale or 1
  local inner=175+180*(ds-1) -- preserve default shape, reflow as the dial changes
  local sideInner=inner+133*ms+10
  local radius=cfg.curve>0.0001 and 1650/cfg.curve or nil
  local function region(u,flat)
    if flat then return 'dial' end
    return math.abs(u)>=318 and (u<0 and 'left' or 'right') or 'module'
  end
  local function localPoint(u,v,flat,group)
    group=group or region(u,flat)
    if group=='curvedModule' then
      -- Keep gauge radii centered on the dial, independent of halo curvature.
      local r=math.sqrt(u*u+v*v)
      local k=(180*ds+(r-180)*ms)/r
      return u*k,v*k
    end
    if group=='dial' then u=u*ds; v=v*ds
    elseif group=='module' then
      u=(u<0 and -1 or 1)*(inner+(math.abs(u)-175)*ms); v=v*ms
    elseif group=='left' then u=-sideInner+(u+318-(v+82)*10/172)*ls; v=v*ls
    elseif group=='right' then u=sideInner+(u-318)*rs; v=v*rs end
    if flat or not radius then return u,v end
    local a=u/radius
    return (radius-v)*math.sin(a),radius-(radius-v)*math.cos(a)
  end
  local arcEnd=sideInner+522*math.max(ls,rs)
  local arcV=-math.max(196,180*ds+20,150*math.max(ls,rs,ms)+20)
  -- Fit the complete composition so toggling a zone never moves the others.
  -- Keep each projected envelope for hit testing only the visible regions.
  local minX,maxX,minY,maxY=0,0,0,0
  local hitRegions={}
  local function envelope(u0,u1,v0,v1,group,visible,steps)
    local x0,x1,y0,y1=math.huge,-math.huge,math.huge,-math.huge
    for i=0,steps do
      local u=u0+(u1-u0)*i/steps
      local x,y=localPoint(u,v0,group=='dial',group)
      x0,x1,y0,y1=math.min(x0,x),math.max(x1,x),math.min(y0,y),math.max(y1,y)
      x,y=localPoint(u,v1,group=='dial',group)
      x0,x1,y0,y1=math.min(x0,x),math.max(x1,x),math.min(y0,y),math.max(y1,y)
    end
    minX,maxX,minY,maxY=math.min(minX,x0),math.max(maxX,x1),math.min(minY,y0),math.max(maxY,y1)
    if visible then hitRegions[#hitRegions+1]={left=x0,right=x1,top=y0,bottom=y1} end
  end
  envelope(-840,-318,-145,130,'left',left,64)
  envelope(318,840,-100,130,'right',right,64)
  envelope(-310,-160,-150,150,'curvedModule',center,64)
  envelope(160,310,-150,150,'curvedModule',center,64)
  envelope(-184,184,-205,230,'dial',center,64)
  if cfg.outerArc then
    envelope(-arcEnd,arcEnd,arcV,arcV,'arc',false,96)
    -- Narrow hit regions follow the arc instead of covering the open space below it.
    for i=0,23 do
      local u=-arcEnd+2*arcEnd*i/24
      local x0,y0=localPoint(u,arcV,false,'arc')
      local x1,y1=localPoint(u+2*arcEnd/24,arcV,false,'arc')
      hitRegions[#hitRegions+1]={left=x0,right=x1,top=math.min(y0,y1)-8,bottom=math.max(y0,y1)+8}
    end
  end
  local s=math.min(math.min(width/1920,height/1080)*cfg.scale,
    (width-32)/(maxX-minX),(height-32)/(maxY-minY))
  local ox=math.max(16-minX*s,math.min(width-16-maxX*s,width/2+(previewX or cfg.x)*s))
  local oy=math.max(16-minY*s,math.min(height-16-maxY*s,height/2+((previewY or cfg.y)-5)*s))
  function self.point(u,v,flat,group)
    local x,y=localPoint(u,v,flat,group)
    return vec2(ox+x*s,oy+y*s)
  end
  -- Mouse deltas use CSP UI pixels. Convert through the actual fitted scale,
  -- and start from the visible position (not a previously clamped request).
  for _,r in ipairs(hitRegions) do
    r.left,r.right=ox+r.left*s,ox+r.right*s
    r.top,r.bottom=oy+r.top*s,oy+r.bottom*s
  end
  self.drag={regions=hitRegions,scale=s,left=ox+minX*s,right=ox+maxX*s,top=oy+minY*s,bottom=oy+maxY*s,
    x=(ox-width/2)/s,y=(oy-height/2)/s+5,
    minX=math.max(-960,(16-minX*s-width/2)/s),
    maxX=math.min(960,(width-16-maxX*s-width/2)/s),
    minY=math.max(-540,(16-minY*s-height/2)/s+5),
    maxY=math.min(540,(height-16-maxY*s-height/2)/s+5)}
  function self.quad(u,v,w,h,texture,uv,flat,group)
    uv=uv or {0,0,1,1}; group=group or region(u+w/2,flat)
    return {texture or whiteTexture,
      self.point(u,v,flat,group),self.point(u+w,v,flat,group),self.point(u+w,v+h,flat,group),self.point(u,v+h,flat,group),
      vec2(uv[1],uv[2]),vec2(uv[3],uv[2]),vec2(uv[3],uv[4]),vec2(uv[1],uv[4])}
  end

  function self.draw(q,color,alpha)
    self.quads=self.quads+1
    if alpha then color=rgbm(color.r,color.g,color.b,color.mult*alpha) end
    ui.drawImageQuad(q[1],q[2],q[3],q[4],q[5],color,q[6],q[7],q[8],q[9])
  end

  function self.rect(u,v,w,h,color,flat)
    self.draw(self.quad(u,v,w,h,nil,nil,flat),color)
  end

  function self.image(texture,u,v,w,h,color,flat,strips)
    strips=strips or 1
    for i=0,strips-1 do
      self.draw(self.quad(u+w*i/strips,v,w/strips,h,texture,{i/strips,0,(i+1)/strips,1},flat),color)
    end
  end

  -- Text meshes are cached by complete string and location. The cache is bounded
  -- and reset in one small batch to avoid unbounded growth in long sessions.
  function self.text(str,u,v,size,color,style,align,maxWidth,flat,tracking,group)
    group=group or region(u,flat)
    str=tostring(str); style=style or 'labels'; tracking=tracking or 1
    local key=table.concat({str,u,v,size,style,align or '',maxWidth or 0,flat and 1 or 0,tracking,group},'|')
    local mesh=self.textCache[key]
    if not mesh then
      local font=glyphs[style]; local scale=size/font.cap; local width=0
      for i=1,#str do
        local g=font.glyphs[tostring(str:byte(i))] or font.glyphs['63']
        width=width+g.advance*scale+tracking
      end
      width=math.max(0,width-tracking)
      if maxWidth and width>maxWidth then
        local f=maxWidth/width; scale=scale*f; tracking=tracking*f; width=maxWidth
      end
      local x=u-(align=='center' and width/2 or align=='right' and width or 0)
      mesh={}
      for i=1,#str do
        local g=font.glyphs[tostring(str:byte(i))] or font.glyphs['63']
        if str:byte(i)~=32 then
          mesh[#mesh+1]=self.quad(x+g.x*scale,v+(g.y+font.cap)*scale,g.w*scale,g.h*scale,font.texture,g.uv,flat,group)
        end
        x=x+g.advance*scale+tracking
      end
      if self.cacheCount>=512 then self.textCache={}; self.cacheCount=0 end
      self.textCache[key]=mesh; self.cacheCount=self.cacheCount+1
    end
    for i=1,#mesh do self.draw(mesh[i],color) end
  end

  -- All gauge artwork shares a 640x320 design atlas centered at (0,0).
  -- Crop UVs instead of stretching a shorter fill; outlines retain their shape.
  local function gaugeQuad(side,top,bottom,texture)
    local u=side==1 and -310 or 160
    return self.quad(u,top,150,bottom-top,texture,
      {(u+320)/640,(top+160)/320,(u+470)/640,(bottom+160)/320},false,'curvedModule')
  end
  local function energyLabels()
    for side,label in ipairs({'RECHARGE','DEPLOY'}) do
      local sign=side==1 and -1 or 1
      local span=side==1 and 44 or 26
      for i=1,#label do
        local a=math.rad(-span/2+span*(i-1)/(#label-1))
        self.text(label:sub(i,i),sign*206*math.cos(a),206*math.sin(a)-4,
          10,self.c.white,nil,'center',nil,false,1,'curvedModule')
      end
    end
  end

  -- Capture static draw calls once: no extra canvas allocation, shader compilation,
  -- filesystem reads or per-frame rendering of glow layers.
  local originalDraw=self.draw
  self.draw=function(q,color,alpha) self.static[#self.static+1]={q,color,alpha} end
  local c=self.c; local n=cfg.strips
  if left then
    self.image('assets/left_fill.png',-830,-92,512,192,c.glass,false,n)
    self.image('assets/left_rim.png',-830,-92,512,192,c.accent,false,n)
  end
  if right then
    self.image('assets/right_fill.png',318,-92,512,192,c.glass,false,n)
    self.image('assets/right_rim.png',318,-92,512,192,c.accent,false,n)
  end
  if center then
    for side=1,2 do
      self.draw(gaugeQuad(side,-150,150,'assets/curved_pedal_fill.png'),rgba({18,52,66},opacity))
      self.draw(gaugeQuad(side,-150,150,'assets/curved_pedal_rim.png'),c.accent)
      self.draw(gaugeQuad(side,-150,150,'assets/curved_energy_rim.png'),rgba({50,150,194},opacity))
      self.draw(gaugeQuad(side,-150,150,'assets/curved_energy_fill.png'),rgba({10,50,112},opacity))
    end
    self.text('BRAKE',-246,127,12,c.dim,nil,'center',nil,false,1,'curvedModule')
    self.text('THROTTLE',246,127,12,c.dim,nil,'center',nil,false,1,'curvedModule')
    self.image('assets/dial_fill.png',-180,-180,360,360,c.glass,true)
    self.image('assets/dial_rim.png',-180,-180,360,360,c.accent,true)
  end
  if right then
    self.text('ACTIVE',347,-62,12,c.white)
    self.text('AERO',347,-44,12,c.white)
    self.text('GEARS',620,-57,12,c.dim,nil,'center')
    self.text('RPM x1000',624,108,12,c.dim,nil,'center')
    for _,tick in ipairs(RPM.ticks(cfg.rpmMax)) do
      local u=430+360*tick.fraction
      self.rect(u,62,1.2,5,c.dim)
      if tick.label then self.text(tick.label,u,72,9,c.dim,nil,'center',32) end
    end
  end
  -- Exactly the same image rectangle, strip boundaries, projection and skew
  -- as the timing panel; the alpha mask contains the constant-inset row outline.
  -- The row highlight is selected dynamically below (lower row or solo center).
  if cfg.outerArc then
    for i=0,95 do
      local u=-arcEnd+2*arcEnd*i/96
      self.draw(self.quad(u,arcV,2*arcEnd/96+0.2,1.5,nil,nil,false,'arc'),c.accent,0.65)
    end
  end
  self.draw=originalDraw

  self.highlights={regular={},solo={},leader={}}
  for mode,texture in pairs({regular='assets/player_highlight.png',solo='assets/player_highlight_solo.png',leader='assets/player_highlight_leader.png'}) do
    for i=0,n-1 do
      self.highlights[mode][i+1]=self.quad(-830+512*i/n,-92,512/n,192,texture,{i/n,0,(i+1)/n,1})
    end
  end

  self.pedals={}; self.rpm={}; self.gears={}
  for side=1,2 do
    self.pedals[side]={}
    for i=1,PEDAL_SEGMENTS do
      local bottom=110-(i-1)*220/PEDAL_SEGMENTS
      self.pedals[side][i]=gaugeQuad(side,bottom-220/PEDAL_SEGMENTS+2,bottom,'assets/curved_pedal_segments.png')
    end
  end
  for i=1,48 do self.rpm[i]=self.quad(430+(i-1)*7.5,46,7.5,5) end
  local gearCount=math.max(1,math.min(12,cfg.gearCount or 8))
  local gearStep=344/gearCount
  local gearBox=math.min(36,gearStep-4)
  for gear=0,gearCount do self.gears[gear]=self.quad(454+gear*gearStep-gearBox/2,-24,gearBox,43) end
  self.chargeBg=self.quad(-64,178,128,48,'assets/battery.png',nil,true)

  local function drawHighlight(t,board)
    if board then
      -- Crop the existing approved mask to the row, and move all projected strips
      -- through the same skew/curve as the panel. Transparent atlas margins are excluded.
      for i=0,n-1 do
        self.draw(self.quad(-830+512*i/n,board.p.x-18.5,512/n,68,
          'assets/player_highlight.png',{i/n,104/192,(i+1)/n,172/192}),c.accent)
      end
    else
    local highlight=self.highlights[t.leaderFirst and 'leader' or t.solo and 'solo' or 'regular']
    for i=1,#highlight do self.draw(highlight[i],c.accent) end
    end
  end

  local function drawCenter(t)
    for side,value in ipairs({t.brake,t.throttle}) do
      for i=1,PEDAL_SEGMENTS do
        self.draw(self.pedals[side][i],c.inactive)
        local f=math.max(0,math.min(1,value*PEDAL_SEGMENTS-(i-1)))
        if f>0 then self.draw(self.pedals[side][i],side==1 and c.brake or c.green,f) end
      end
    end
    -- Continuous bottom-up fill inside the rounded energy mask.
    local top=-206*math.sin(math.rad(27))-23
    local bottom=-top
    for side,value in ipairs({t.recharge or 0,t.deploy or 0}) do
      value=math.max(0,math.min(1,value))
      if value>0 then self.draw(gaugeQuad(side,bottom-(bottom-top)*value,bottom,
        'assets/curved_energy_fill.png'),rgba({70,180,255},opacity)) end
    end
    energyLabels()
    local kmh=math.floor(t.speed+0.5); local mph=math.floor(t.speed*0.6213711922+0.5)
    local mphFirst=cfg.units=='MPH'
    self.text(mphFirst and 'MPH' or 'KM/H',0,-127,13,c.white,nil,'center',nil,true)
    self.text(tostring(mphFirst and mph or kmh),0,-99,49,c.white,nil,'center',236,true,1)
    -- Highlight BOOST from the displayed deploy gauge, with the same damping.
    -- Exactly 50% remains plain; DRS/P2P fallback deploy is eligible too.
    local function inactiveBox(v)
      local border=rgba({125,139,148},opacity*0.8)
      self.rect(-112,v,224,27,rgba({65,75,83},opacity*0.55),true)
      self.rect(-112,v,224,1.5,border,true)
      self.rect(-112,v+25.5,224,1.5,border,true)
      self.rect(-112,v,1.5,27,border,true)
      self.rect(110.5,v,1.5,27,border,true)
    end
    if (t.deploy or 0)>0.5 then
      self.image('assets/boost_glow.png',-124,-27,248,48,c.glow,true)
      self.rect(-112,-18,224,27,c.green,true)
      self.rect(-112,-18,224,1.5,c.green,true)
      self.rect(-112,7.5,224,1.5,c.green,true)
      self.text('BOOST',0,-11,12,c.white,nil,'center',205,true,2)
    else
      inactiveBox(-18)
      self.text('BOOST',0,-11,12,c.dim,nil,'center',nil,true,2)
    end
    inactiveBox(14)
    self.text(t.ers and 'OVERTAKE' or 'NO ERS',0,21,12,c.dim,nil,'center',205,true,2)
    self.text(tostring(mphFirst and kmh or mph),0,57,38,c.white,nil,'center',205,true)
    self.text(mphFirst and 'KM/H' or 'MPH',0,110,12,c.dim,nil,'center',nil,true)
    self.draw(self.chargeBg,rgba({5,15,26},opacity)) -- empty battery silhouette remains visible without KERS
    if t.ers then
      if t.charge>0 then self.draw(self.quad(-64,178,128*t.charge,48,'assets/battery.png',{0,0,t.charge,1},true),rgba({46,212,255},opacity)) end
      self.image('assets/bolt.png',-10,186,16,30,c.white,true)
    else self.text('--',0,193,13,c.dim,nil,'center',nil,true) end
  end

  local function drawOpponent(row,y,alpha,position)
    if alpha<=0.001 then return end
    local dim=rgbm(c.dim.r,c.dim.g,c.dim.b,opacity*alpha)
    local white=rgbm(1,1,1,opacity*alpha)
    self.text(position or row.position,-779,y+2,23,dim,'names')
    self.text(row.name,-723,y,29,white,'names',nil,354)
  end

  local function drawChange(change,y)
    if change.alpha<=.001 then return end
    local up=change.gain>0
    local color=rgba(up and {82,245,150} or {255,90,85},opacity*change.alpha)
    local x=-464
    y=y+15+(up and 12 or -12)*(1-change.entry)
    local head=self.quad(x-14,up and y-17 or y,28,17)
    if up then
      head[2]=self.point(x-1,y-17)
      head[3]=self.point(x+1,y-17)
    else
      head[4]=self.point(x+1,y+17)
      head[5]=self.point(x-1,y+17)
    end
    self.draw(head,color)
    self.rect(x-5,up and y or y-14,10,14,color)
    self.rect(x+20,y-2,19,5,color)
    if up then self.rect(x+27,y-9,5,19,color) end
    self.text(tostring(math.abs(change.gain)),x+43,y-12,25,color,'names',nil,50)
  end

  local function drawRows(t,board)
    if board then
      local change=board.passed or board.loss
      if change then drawOpponent(change,change.y,change.fade) end
      drawOpponent(board.opponent,board.o.x,board.opponentAlpha,
        board.loss and board.loss.rivalPosition)
      self.text(change and change.playerPosition or t.player.position,-779,board.p.x+4,23,c.accent,'names')
      self.text(t.player.name,-723,board.p.x,31,c.accent,'names',nil,change and 227 or 354)
      if change then drawChange(change,board.p.x) end
    else
    if t.leaderFirst then
      self.text(t.player.position,-779,-49.5,23,c.accent,'names')
      self.text(t.player.name,-723,-53.5,31,c.white,'names',nil,354)
      self.text(t.ahead.position,-779,34.5,23,c.dim,'names')
      self.text(t.ahead.name,-723,30.5,29,c.white,'names',nil,354)
    else
    if not t.solo then
      self.text(t.ahead.position,-779,-47,23,c.dim,'names')
      self.text(t.ahead.name,-723,-49,29,c.white,'names',nil,300)
    end
    local rowOffset=t.solo and -42 or 0
    self.text(t.player.position,-779,34.5+rowOffset,23,c.accent,'names')
    self.text(t.player.name,-723,30.5+rowOffset,31,c.white,'names',nil,354)
    end
    end
  end

  local function drawPowertrain(t)
    -- DRS is a proxy for the reference's active-aero icon, not universal active aero.
    local phase=t.aeroPhase
    if phase==nil then phase=t.aeroActive and 1 or 0 end -- static fixtures
    local idle=t.aeroAvailable and c.accent or c.dim
    local aeroColor=rgbm(idle.r+(c.green.r-idle.r)*phase,
      idle.g+(c.green.g-idle.g)*phase,idle.b+(c.green.b-idle.b)*phase,opacity)
    -- Both lines rotate clockwise / -> horizontal. Their ordering stays fixed:
    -- left becomes short/upper, right becomes long/lower, exactly as approved.
    for _,pose in ipairs(Aero.poses(phase)) do
      local v=Aero.vertices(pose,373.5,0)
      local q={whiteTexture}
      for i=1,4 do q[i+1]=self.point(v[i][1],v[i][2],false,'right') end
      q[6],q[7],q[8],q[9]=vec2(0,0),vec2(1,0),vec2(1,1),vec2(0,1)
      self.draw(q,aeroColor)
    end
    local position=t.gearPosition
    if position~=nil then
      position=math.max(0,math.min(gearCount,position))
      local u=454+position*gearStep
      -- Use the same projected quad as the existing gear row, moving continuously.
      local q=position==math.floor(position) and self.gears[position] or
        self.quad(u-gearBox/2,-24,gearBox,43)
      self.draw(q,c.accent,.32)
    end
    for gear=0,gearCount do
      local u=454+gear*gearStep
      local reverse=gear==0 and t.gear==-1
      local selected=t.gear==gear or reverse
      if position==nil and selected then self.draw(self.gears[gear],c.accent,.32) end
      local weight=position~=nil and math.max(0,1-math.abs(gear-position)) or (selected and 1 or 0)
      local size=20+5*weight
      local pulse=gear==0 and (t.slotScale or 1) or 1
      local label=gear==0 and (t.slotLetter or (reverse and 'R' or 'N')) or tostring(gear)
      local color=rgbm(c.dim.r+(c.white.r-c.dim.r)*weight,
        c.dim.g+(c.white.g-c.dim.g)*weight,c.dim.b+(c.white.b-c.dim.b)*weight,opacity)
      -- Expand about the glyph center instead of shifting its baseline down.
      self.text(label,u,-12-size*(pulse-1)/2,size*pulse,color,nil,'center',(gearStep-5)*pulse)
    end
    if t.gear>gearCount then self.text(t.gear,820,26,24,c.white,nil,'center') end
    local fraction=RPM.fraction(t.rpm,cfg.rpmMax)
    local atLimit=fraction>=0.9
    local rpm=fraction*48
    for i=1,48 do
      self.draw(self.rpm[i],c.inactive)
      local f=math.max(0,math.min(1,rpm-(i-1)))
      if f>0 then
        local z=(i-1)/47
        local segment=f==1 and self.rpm[i] or self.quad(430+(i-1)*7.5,46,7.5*f,5)
        self.draw(segment,atLimit and rgbm(1,0.25,0.22,opacity) or
          rgbm((47-4*z)/255,(224+3*z)/255,(208-86*z)/255,opacity))
      end
    end
  end

  -- The panel masks start ten pixels below their atlas origin. Match the
  -- top corners in build_assets.py and project the text with the same skew.
  local flagColors={yellow=rgba({255,223,0},opacity),green=rgba({0,214,36},opacity),
    blue=rgba({51,149,255},opacity),checkered=rgba({248,250,252},opacity)}
  local ink=rgba({5,9,8},opacity)
  local banners={}
  local function addBanner(group,start,finish)
    local panel={group=group,start=start,width=finish-start,background={}}
    for i=0,n-1 do
      local u=start+panel.width*i/n
      panel.background[i+1]=self.quad(u,-118,panel.width/n,36,nil,nil,false,group)
    end
    banners[#banners+1]=panel
  end
  if left then addBanner('left',-813,-333) end
  if right then addBanner('right',333,813) end
  local font=glyphs.labels
  local function makeCaption(text)
    local caption={width=0}
    local scale=23/font.cap
    for i=1,#text do
      local byte=text:byte(i)
      if byte==1 then
        -- The ASCII atlas has no bullet. Center a small separator between words.
        caption[#caption+1]={x=caption.width+4,y=-103,width=6,height=6,
          uv={0,0,1,1},texture=whiteTexture}
        caption.width=caption.width+14
      else
        local glyph=font.glyphs[tostring(byte)] or font.glyphs['63']
        if byte~=32 then
          caption[#caption+1]={x=caption.width+glyph.x*scale,y=-112+(glyph.y+font.cap)*scale,
            width=glyph.w*scale,height=glyph.h*scale,uv=glyph.uv}
        end
        caption.width=caption.width+glyph.advance*scale+1
      end
    end
    caption.width=caption.width+32
    return caption
  end
  local captions={yellow=makeCaption('YELLOW FLAG'),green=makeCaption('GREEN FLAG'),
    blue=makeCaption('BLUE FLAG'),checkered=makeCaption('CHECKERED FLAG')}
  -- Three rows of checks scroll with the caption and share its edge clipping.
  local finish=captions.checkered
  local gridStart=finish.width-14
  for col=0,5 do
    for row=0,2 do
      if (row+col)%2==0 then
        finish[#finish+1]={x=gridStart+12*col,y=-118+12*row,width=12,height=12,
          uv={0,0,1,1},texture=whiteTexture}
      end
    end
  end
  finish.width=finish.width+72
  local lastDriver,driverCaption
  local function flagCaption(t)
    if t.flag~='blue' or not t.flagDriver then return captions[t.flag] end
    if t.flagDriver~=lastDriver then
      lastDriver=t.flagDriver
      driverCaption=makeCaption('BLUE FLAG  \1  '..lastDriver)
    end
    return driverCaption
  end
  local function drawBanner(panel,caption,color,time)
    for _,quad in ipairs(panel.background) do self.draw(quad,color) end
    local origin=8-(time*80)%caption.width-caption.width
    while origin<panel.width do
      for _,g in ipairs(caption) do
        local x=origin+g.x
        local a,b=math.max(0,x),math.min(panel.width,x+g.width)
        if b>a then
          local uv=g.uv
          local span=uv[3]-uv[1]
          local crop={uv[1]+span*(a-x)/g.width,uv[2],uv[1]+span*(b-x)/g.width,uv[4]}
          self.draw(self.quad(panel.start+a,g.y,b-a,g.height,g.texture or font.texture,crop,false,panel.group),ink)
        end
      end
      origin=origin+caption.width
    end
  end

  local finishRing
  local function drawFinishRing()
    if not finishRing then
      finishRing={}
      for i=0,72 do
        local angle=i*math.pi/36
        finishRing[i]=self.point(169*math.cos(angle),169*math.sin(angle),true)
      end
    end
    for i=1,72 do
      ui.drawLine(finishRing[i-1],finishRing[i],i%2==0 and ink or flagColors.checkered,6*ds*s)
    end
  end

  local function drawFlag(t)
    local color=flagColors[t.flag]
    local caption=flagCaption(t)
    for _,panel in ipairs(banners) do drawBanner(panel,caption,color,t.flagTime) end
    if center and t.flagTime%0.5<0.25 then
      if t.flag=='checkered' then drawFinishRing()
      else ui.drawCircle(self.point(0,0,true),169*ds*s,color,96,6*ds*s) end
    end
  end

  function self.render(t)
    self.quads=0
    for i=1,#self.static do local q=self.static[i]; self.draw(q[1],q[2],q[3]) end
    local board=t.leaderboardMotion
    if left then drawHighlight(t,board) end
    if center then drawCenter(t) end
    if left then drawRows(t,board) end
    if right then drawPowertrain(t) end
    if t.flag then drawFlag(t) end
    if center then
      if t.demo then self.text('DEMO',0,-188,8,rgba({159,184,200},opacity*0.45),nil,'center',nil,true,2)
      elseif not t.physics then self.text('PHYSICS N/A',0,244,10,c.dim,nil,'center',nil,true) end
    end
  end
  return self
end
return M
