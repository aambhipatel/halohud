import unittest
from headless import Harness

class LeaderboardMotionTests(unittest.TestCase):
    def test_pass_swap_hold_and_return(self):
        h=Harness();h.lua.execute("""
          local M=require('leaderboard_motion')
          for _,ms in ipairs({200,450,900}) do
            local s=M.new()
            local t={player={position='5'},ahead={position='4',name='A'}}
            M.update(s,t,0,ms)
            t.player.position='4';t.ahead={position='3',name='B'}
            local function step(n)
              for i=1,n do M.update(s,t,ms/22500,ms) end
            end
            step(10)
            assert(s.passed.name=='A' and s.passed.fade<.1 and s.opponentAlpha==0)
            step(12)
            assert(s.p.x==-45.5 and s.passed.y==27 and s.passed.position=='5')
            assert(s.passed.playerPosition=='4' and s.passed.gain==1 and s.passed.alpha==1)
            step(58)
            assert(s.p.x==30.5 and s.opponent.name=='B' and s.opponentAlpha==1)
            assert(s.passed.alpha==1 and s.passed.fade==0)
            step(25)
            assert(not s.passed and s.p.v==0)
          end
        """)

    def test_rapid_pass_and_interrupted_hold(self):
        h=Harness();h.lua.execute("""
          local M=require('leaderboard_motion')
          for _,ms in ipairs({200,450,900}) do
            local s=M.new()
            local t={player={position='5'},ahead={position='4',name='A'}}
            M.update(s,t,0,ms)
            t.player.position='4';t.ahead={position='3',name='B'}
            for i=1,28 do M.update(s,t,ms/28000,ms) end
            local y=s.p.x
            t.player.position='2';t.ahead={position='1',name='C'}
            M.update(s,t,0,ms)
            assert(s.p.x==y and s.passed.name=='B' and s.passed.fade>.999)
            for i=1,28 do M.update(s,t,ms/28000,ms) end
            assert(s.passed.gain==3 and s.passed.alpha==1)
            t.player.position='1';t.leaderFirst=true
            M.update(s,t,.016,ms);assert(not s.passed and s.o.v>0)
          end
        """)

    def test_vertical_swap_reversal_and_solo_fade(self):
        h=Harness();h.lua.execute("""
          local M=require('leaderboard_motion');local s=M.new()
          local t={solo=false,leaderFirst=false,ahead={position='1',name='BEARMAN'}}
          M.update(s,t,0,450);assert(s.p.x==30.5 and s.o.x==-49)
          t.leaderFirst=true;M.update(s,t,.03,450);assert(s.p.x<30.5)
          local x,v=s.p.x,s.p.v;t.leaderFirst=false;M.update(s,t,0,450)
          assert(s.p.x==x and math.abs(s.p.v-v)<1e-10)
          for i=1,120 do M.update(s,t,1/60,450) end
          assert(s.p.x==30.5 and s.o.x==-49)
          t.solo=true;t.ahead={position='',name=''}
          M.update(s,t,.03,450);assert(s.opponent.name=='BEARMAN')
          for i=1,120 do M.update(s,t,1/60,450) end
          assert(s.p.x==-11.5 and s.opponentAlpha==0)
          t.solo=false;t.leaderFirst=true;t.ahead={position='2',name='RUSSELL'}
          for i=1,120 do M.update(s,t,1/60,450) end
          assert(s.p.x==-53.5 and s.o.x==30.5 and s.opponentAlpha==1)
        """)

    def test_crossover_fades_opponent_and_shared_highlight_projection(self):
        h=Harness();h.lua.execute("""
          local M=require('leaderboard_motion');local S=require('settings');local R=require('renderer');local T=require('telemetry')
          local t=T.new();t.solo=false;t.leaderFirst=false;t.ahead.name='BEARMAN'
          local m=M.new();M.update(m,t,0,450)
          m.p.x=0;m.o.x=0;M.update(m,t,0,450);assert(m.opponentAlpha==0)
          m.p.x=-15;t.leaderboardMotion=m
          local r=R.new(S.read(nil),1920,1080);local draw=r.draw;local count=0
          r.draw=function(q,...)
            if q[1]=='assets/player_highlight.png' then
              local p=r.point(-830+512*count/12,m.p.x-18.5)
              assert(math.abs(q[2].x-p.x)<1e-8 and math.abs(q[2].y-p.y)<1e-8)
              assert(q[6].y==104/192 and q[8].y==172/192);count=count+1
            end
            draw(q,...)
          end
          ui.beginTransparentWindow('test',vec2(),vec2(1920,1080),true,false)
          r.render(t);ui.endTransparentWindow();assert(count==12)
        """)

    def test_duration_control_auto_saves(self):
        h=Harness();h.frame(0)
        h.lua.execute("ui.slider=function(label,v) return label=='##leaderboardDuration' and 0.65 or v end;script.windowMain()")
        h.frame(.41)
        self.assertEqual(float(h.ini['HUD']['LEADERBOARD_ANIMATION_MS']),650)

    def test_live_resize_preserves_transition(self):
        h=Harness(demo='OFF');h.lua.execute("""
          local R=require('renderer');local new=R.new
          R.new=function(...) local r=new(...);local render=r.render
            r.render=function(t) observed=t.leaderboardMotion.p.x;render(t) end;return r end
          uiState={windowSize=vec2(1920,1080)};ac.getUI=function() return uiState end
          ac.getSim=function() return {carsCount=2,currentSessionIndex=0,raceSessionType=3} end
          p={index=0,racePosition=2,gear=1,physicsAvailable=true,driverName=function() return 'Player' end}
          b={index=1,racePosition=1,driverName=function() return 'Bot' end}
          ac.getCar=function(i) return i==0 and p or b end
        """)
        h.frame(0);self.assertEqual(h.lua.globals().observed,30.5)
        h.lua.execute('p.racePosition=1;b.racePosition=2');h.frame(.25)
        x=h.lua.globals().observed
        self.assertLess(x,30.5);self.assertGreater(x,-53.5)
        h.lua.execute('uiState.windowSize=vec2(1280,720)');h.frame(.02)
        self.assertLess(h.lua.globals().observed,x)
        self.assertGreater(h.lua.globals().observed,-53.5)

    def test_ordinary_rank_change_animates_without_layout_change(self):
        h=Harness();h.lua.execute("""
          local M=require('leaderboard_motion');local T=require('telemetry');local s=M.new();local t=T.new()
          t.player.position='13';t.ahead.position='12';t.ahead.name='Bot'
          M.update(s,t,0,450);assert(s.p.x==30.5)
          t.player.position='12';t.ahead.position='11'
          M.update(s,t,.016,450);assert(s.p.x<30.5 and s.p.v<0)
          for i=1,120 do M.update(s,t,1/60,450) end
          assert(s.p.x==30.5 and s.p.v==0)
          t.player.position='13';t.ahead.position='12'
          for i=1,15 do M.update(s,t,.02,450) end
          assert(s.p.x==-45.5 and s.loss.playerPosition=='12' and s.loss.rivalPosition=='13')
          for i=1,12 do M.update(s,t,.02,450) end
          assert(s.p.v>0 and s.o.x<s.p.x and s.loss.playerPosition=='13')
          assert(s.loss.rivalPosition=='12' and s.loss.gain==-1)
          for i=1,10 do M.update(s,t,.02,450) end
          assert(s.p.x==30.5 and s.o.x==-49 and s.loss.alpha==1)
          for i=1,70 do M.update(s,t,.02,450) end
          assert(not s.loss and s.opponentAlpha==1)
        """)

    def test_loss_of_lead_stacked_losses_and_recovery(self):
        h=Harness();h.lua.execute("""
          local M=require('leaderboard_motion');local s=M.new()
          local t={leaderFirst=true,player={position='1'},ahead={position='2',name='A'}}
          M.update(s,t,0,450)
          t.leaderFirst=false;t.player.position='2';t.ahead.position='1'
          M.update(s,t,.02,450);assert(s.p.v>0 and s.loss.gain==-1)
          for i=1,22 do M.update(s,t,.02,450) end
          t.player.position='3';t.ahead={position='2',name='B'}
          M.update(s,t,.02,450);assert(s.loss.gain==-2)
          t.player.position='2';t.ahead={position='1',name='A'}
          M.update(s,t,.02,450);assert(not s.loss and s.passed.gain==1)
          t.player.position='3';t.ahead={position='2',name='B'}
          M.update(s,t,.02,450);assert(not s.passed and s.loss.gain==-1)
          t.solo=true;M.update(s,t,.02,450);assert(not s.loss)
        """)

    def test_opponent_change_and_unchanged_frames(self):
        h=Harness();h.lua.execute("""
          local M=require('leaderboard_motion');local T=require('telemetry');local s=M.new();local t=T.new()
          t.player.position='5';t.ahead.position='4';t.ahead.name='A'
          M.update(s,t,0,450)
          for i=1,30 do M.update(s,t,1/60,450) end
          assert(s.p.x==30.5 and s.o.x==-49)
          t.ahead.name='B';M.update(s,t,.016,450)
          assert(s.o.x<-49 and s.opponent.name=='B' and s.a.x<1)
        """)

    def test_demo_exercises_board_transitions(self):
        h=Harness();h.lua.execute("""
          local T=require('telemetry');local M=require('leaderboard_motion');local t=T.new();local s=M.new()
          T.demo(t,0,'FULL');M.update(s,t,0,450);assert(t.player.position=='13')
          T.demo(t,6.1,'FULL');M.update(s,t,.016,450);assert(s.p.x<30.5)
          T.demo(t,12.1,'FULL');assert(t.leaderFirst and t.player.position=='1')
          T.demo(t,18.1,'FULL');assert(t.solo and t.ahead.name=='')
          T.demo(t,24.1,'FULL');assert(not t.solo and not t.leaderFirst)
        """)
