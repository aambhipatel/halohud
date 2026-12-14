import unittest
from headless import Harness


class RPMTests(unittest.TestCase):
    def test_source_priority_and_invalid_candidates(self):
        Harness().lua.execute('''
          local R=require('rpm_scale')
          for _,v in ipairs({0,-1,999,30001,math.huge,0/0,'12000',false}) do
            assert(not R.valid(v))
            assert(R.select(nil,v,7500,9000,15000)==7500)
          end
          assert(R.select(nil,nil,nil,9000,15000)==9000)
          assert(R.select(nil,nil,nil,0,15000)==15000)
          assert(R.select(nil,8700,9000,12000,15000)==8700)
          assert(R.select({live=true,rpmMax=8200},8700,9000,0,15000)==8200)
          assert(R.select({live=false},8700,9000,0,15000)==15000)
        ''')

    def test_ticks_labels_and_projected_bar_angles(self):
        Harness().lua.execute('''
          local R=require('rpm_scale')
          local Renderer=require('renderer')
          local c=require('settings').read(nil)
          for _,limit in ipairs({7500,9000,12000,14500,15000,8750}) do
            local ticks=R.ticks(limit)
            assert(ticks[1].label=='0' and ticks[#ticks].fraction==1)
            assert(tonumber(ticks[#ticks].label)*1000==limit)
            local last=-1
            for _,tick in ipairs(ticks) do
              if tick.label then
                assert(tick.fraction-last>.1 and #tick.label<=5)
                assert(math.abs(tonumber(tick.label)*1000-tick.fraction*limit)<.01)
                last=tick.fraction
              end
            end
            c.rpmMax=limit
            local r=Renderer.new(c,1920,1080)
            local t=require('telemetry').new()
            local draw=r.draw
            local endpoint,inBar
            r.draw=function(q,color,...)
              if q==r.rpm[1] then inBar=true end
              if inBar and q[1]=='assets/white.png' and color~=r.c.inactive then
                endpoint=q[3]
              end
              draw(q,color,...)
            end
            for _,fraction in ipairs({0,.5,.999,1,1.1}) do
              t.rpm=limit*fraction
              endpoint,inBar=nil,false
              ui.beginTransparentWindow('test',vec2(),vec2(1920,1080),true,false)
              r.render(t)
              ui.endTransparentWindow()
              if fraction==0 then assert(not endpoint);endpoint=r.rpm[1][2] end
              local expected=(430+360*math.min(1,fraction))/1650
              local angle=math.atan((endpoint.x-960)/(1650+535-endpoint.y))
              assert(math.abs(angle-expected)<1e-6)
            end
          end
        ''')

    def test_late_physics_focus_switch_and_restart(self):
        h=Harness(demo='OFF',overrides={'DEBUG_MODE':1})
        h.lua.execute('''
          logs={};reads=0;engine=0;id='first'
          ac.log=function(m) logs[#logs+1]=m end
          sim={carsCount=1,currentSessionIndex=0,focusedCar=0}
          player={index=0,physicsAvailable=false,rpmLimiter=0,rpm=500,driverName=function() return 'Player' end}
          ac.getSim=function() return sim end
          ac.getCar=function(i) assert(i==0);return player end
          ac.getCarID=function(i) assert(i==0);return id end
          ac.INIConfig.carData=function(i,file)
            assert(i==0 and file=='engine.ini');reads=reads+1
            return {get=function(_,section,key) assert(section=='ENGINE_DATA' and key=='LIMITER');return engine end}
          end
          local R=require('renderer');local new=R.new
          R.new=function(c,...) applied=c.rpmMax;return new(c,...) end
        ''')
        g=h.lua.globals()
        h.frame(.1);self.assertEqual(g.applied,15000)
        g.engine=9000;h.frame(1.1);self.assertEqual(g.applied,9000)
        g.player.physicsAvailable=True;g.player.rpmLimiter=7500
        h.frame(.02);self.assertEqual(g.applied,7500)
        g.player.rpm=7500;g.player.isEngineLimiterOn=True
        h.frame(.02);h.frame(.02)
        self.assertEqual(sum('peak=7500' in m for m in g.logs.values()),1)
        g.sim.focusedCar=2;h.frame(.02);self.assertEqual(g.applied,7500)
        g.player.rpmLimiter=0;g.id='second';g.engine=12000
        h.frame(.02);self.assertEqual(g.applied,12000)
        g.engine=14500;g.sessionStartCallback(0,True)
        h.frame(.02);self.assertEqual(g.applied,14500)
        self.assertEqual(g.reads,5)
