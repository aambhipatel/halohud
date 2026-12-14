import unittest
from headless import Harness


class ConfigUpgradeTests(unittest.TestCase):
    def test_existing_config_wins_and_missing_options_use_schema(self):
        h = Harness(overrides={'X_OFFSET': 42, 'THEME': 'ICE'})
        del h.ini['HUD']['DRS_CHIME_BOOST']
        h.lua.execute('''
          io.copyFile=function() error('must not copy over settings') end
          local S=require('settings')
          local read=S.read
          S.read=function(...)
            local cfg,migrated=read(...)
            assert(cfg.x==42 and cfg.theme=='ICE' and cfg.drsBoost==1)
            return cfg,migrated
          end
        ''')
        self.assertTrue(h.frame(1))
        self.assertEqual(h.saves, 0)

    def test_first_launch_creates_config_once_and_reload_preserves_it(self):
        h = Harness()
        h.lua.execute('''
          copies=0
          io.fileExists=function(path) return copies>0 and path==__dirname..'/config.ini' end
          io.copyFile=function(src,dst,exclusive)
            assert(src==__dirname..'/defaults.ini' and dst==__dirname..'/config.ini' and exclusive)
            copies=copies+1
            return true
          end
        ''')
        self.assertTrue(h.frame(1))
        h.lua.execute("ui.button=function(label) return label=='Reload config.ini' end;script.windowMain()")
        self.assertEqual(h.lua.globals().copies, 1)
        self.assertEqual(h.saves, 0)
