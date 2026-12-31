import math
import unittest
from headless import Harness


class RaceFlagsTests(unittest.TestCase):
    def setup_race(self, **options):
        h = Harness(demo='OFF', overrides=options)
        h.lua.execute('''
          sim={carsCount=1,currentSessionIndex=0,raceSessionType=ac.SessionType.Race,
            isSessionStarted=true,raceFlagType=ac.FlagType.None}
          car={index=0,physicsAvailable=true,racePosition=1,driverName=function() return 'Player' end}
          ac.getSim=function() return sim end
          ac.getCar=function() return car end
          ui.drawCircle=function(p,r,c,n,w) ring={radius=r,color=c,width=w} end
          local R=require('renderer')
          local new=R.new
          R.new=function(...)
            local r=new(...)
            local render=r.render
            r.render=function(t)
              flag,time,driver=t.flag,t.flagTime,t.flagDriver
              render(t)
            end
            return r
          end
        ''')
        return h

    def test_live_transitions_and_flash_cadence(self):
        h=self.setup_race()
        g=h.lua.globals()
        h.frame(0)
        self.assertIsNone(g.flag)
        for signal,flag in [(2,'yellow'),(0,'green')]:
            g.sim.raceFlagType=signal
            for dt,visible in [(0,True),(.25,False),(.25,True)]:
                g.ring=None
                commands=h.frame(dt)
                self.assertEqual(g.flag,flag)
                self.assertEqual(g.ring is not None,visible)
                if visible:
                    self.assertEqual(g.ring.width,6)
                    self.assertEqual(g.ring.radius,169)
                    self.assertEqual(g.ring.color.r,1 if flag=='yellow' else 0)
                bars=[q for q in commands if q[0]=='assets/white.png' and q[2][0]==(1 if flag=='yellow' else 0)
                      and q[2][1]>.8 and q[2][2]<.2]
                self.assertEqual(len(bars),24)
                # Match the inside top corners of the two frame masks.
                inset=1732*math.sin(333/1650)
                self.assertAlmostEqual(bars[11][1][2][0],960-inset,places=4)
                self.assertAlmostEqual(bars[12][1][3][0],960+inset,places=4)
                self.assertTrue(any(q[0]=='assets/labels.png' and q[2][0]<.03 for q in commands))
        h.frame(4.5)
        self.assertIsNone(g.flag)
        g.sim.raceFlagType=1
        h.frame(.1)
        self.assertEqual(g.flag,'green')
        g.sim.raceFlagType=13
        h.frame(.1)
        self.assertEqual(g.flag,'checkered')

    def test_blue_flag_uses_live_cause_and_clears_stale_names(self):
        h=self.setup_race()
        g=h.lua.globals()
        h.lua.execute('''
          sim.carsCount=3
          sim.raceFlagType=ac.FlagType.FasterCar
          sim.raceFlagCause=1
          faster={driverName=function() return 'Oliver Bearman' end}
          other={driverName=function() return 'Jos'..string.char(195,169)..' Silva' end}
          ac.getCar=function(i)
            assert(i>=0 and i<sim.carsCount)
            if i==0 then return car elseif i==1 then return faster else return other end
          end
        ''')
        commands=h.frame(0)
        self.assertEqual(g.flag,'blue')
        self.assertEqual(g.driver,'OLIVER BEARMAN')
        self.assertAlmostEqual(g.ring.color.b,1)
        self.assertEqual(g.ring.width,6)
        def ink(commands):
            return [q for q in commands if q[2][0]<.03 and q[2][1]<.05 and q[2][2]<.05]
        named=ink(commands)
        self.assertTrue(any(q[0]=='assets/white.png' for q in named))
        g.ring=None
        g.sim.raceFlagCause=2
        h.frame(.25)
        self.assertEqual(g.driver,'JOSE SILVA')
        self.assertIsNone(g.ring)
        g.sim.raceFlagCause=-1
        fallback=ink(h.frame(0))
        self.assertEqual(g.flag,'blue')
        self.assertIsNone(g.driver)
        self.assertFalse(any(q[0]=='assets/white.png' for q in fallback))
        self.assertNotEqual(named,fallback)
        for cause in (None,0,3,1.5):
            g.sim.raceFlagCause=cause
            self.assertEqual(ink(h.frame(0)),fallback)
            self.assertIsNone(g.driver)
        g.sim.raceFlagCause=1
        g.faster.isConnected=False
        h.frame(0)
        self.assertIsNone(g.driver)
        g.faster.isConnected=True
        h.lua.execute("faster.driverName=function() return '   ' end")
        h.frame(0)
        self.assertIsNone(g.driver)
        g.faster=None
        h.frame(0)
        self.assertIsNone(g.driver)
        g.sim.raceFlagType=0
        h.frame(0)
        self.assertIsNone(g.flag)

    def test_persistent_start_expires_once_and_restart_rearms(self):
        h=self.setup_race()
        g=h.lua.globals()
        g.sim.raceFlagType=1
        h.frame(0)
        h.frame(4.99)
        self.assertEqual(g.flag,'green')
        h.frame(.02)
        self.assertIsNone(g.flag)
        h.frame(60)
        self.assertIsNone(g.flag)
        g.sessionStartCallback(0,True)
        h.frame(0)
        self.assertEqual(g.flag,'green')
        g.sim.raceFlagType=0
        h.frame(.1)
        self.assertEqual(g.flag,'green')
        h.frame(4.9)
        self.assertIsNone(g.flag)

    def test_no_stale_flags_on_session_change_or_restart(self):
        h=self.setup_race()
        g=h.lua.globals()
        for reset in ('restart','session','replay','practice'):
            g.sim.raceSessionType=3
            g.sim.isReplayActive=False
            g.car.isRaceFinished=False
            g.sim.raceFlagType=2
            h.frame(.1)
            self.assertEqual(g.flag,'yellow')
            g.sim.raceFlagType=0
            if reset=='restart': g.sessionStartCallback(0,True)
            elif reset=='session': g.sim.currentSessionIndex=1
            elif reset=='replay': g.sim.isReplayActive=True
            elif reset=='practice': g.sim.raceSessionType=1
            h.frame(.1)
            self.assertIsNone(g.flag)

    def test_finish_flag_and_player_finish_show_once_and_reset(self):
        for signal in ('flag','player'):
            with self.subTest(signal=signal):
                h=self.setup_race()
                g=h.lua.globals()
                h.lua.execute('''
                  checks=0;white=0
                  ui.drawLine=function(a,b,color,width)
                    assert(width==6)
                    checks=checks+1
                    if color.r>.9 then white=white+1 end
                  end
                ''')
                g.sim.raceFlagType=2
                h.frame(0)
                if signal=='flag': g.sim.raceFlagType=13
                else: g.car.isRaceFinished=True
                commands=h.frame(.1)
                self.assertEqual(g.flag,'checkered')
                self.assertEqual((g.checks,g.white),(72,36))
                for side in (-1,1):
                    panel=[q for q in commands if (q[1][0][0]-960)*side>0]
                    self.assertTrue(any(q[0]=='assets/white.png' and q[2][0]<.03 for q in panel))
                    self.assertTrue(any(q[0]=='assets/labels.png' and q[2][0]<.03 for q in panel))
                g.checks=0
                g.sim.raceFlagType=0
                g.car.isRaceFinished=True
                moved=h.frame(.25)
                self.assertEqual(g.checks,0)
                self.assertNotEqual(commands,moved)
                h.frame(.25)
                self.assertEqual(g.checks,72)
                h.frame(4.5)
                self.assertIsNone(g.flag)
                h.frame(10)
                self.assertIsNone(g.flag)
                g.car.isRaceFinished=False
                g.sessionStartCallback(0,True)
                g.sim.raceFlagType=13
                h.frame(0)
                self.assertEqual(g.flag,'checkered')

    def test_hidden_zones_and_paused_clock(self):
        h=self.setup_race(SHOW_LEFT_ZONE=0,SHOW_CENTER_ZONE=0)
        g=h.lua.globals()
        g.sim.raceFlagType=2
        h.frame(.1)
        g.sim.isPaused=True
        commands=h.frame(.5)
        self.assertEqual(g.time,0)
        self.assertIsNone(g.ring)
        bars=[q for q in commands if q[0]=='assets/white.png' and q[2][0]==1 and q[2][1]>.8 and q[2][2]<.2]
        self.assertEqual(len(bars),12)
        self.assertTrue(all(q[1][0][0]>960 for q in bars))
