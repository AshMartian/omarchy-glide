import importlib.util,tempfile,unittest,json
from pathlib import Path
spec=importlib.util.spec_from_file_location('setup',Path(__file__).resolve().parents[1]/'tools/setup.py')
setup=importlib.util.module_from_spec(spec);spec.loader.exec_module(setup)
class SetupTests(unittest.TestCase):
 def fixture(self,home):
  (home/'.config/hypr').mkdir(parents=True)
  target=home/'.config/hypr/input.lua';target.write_text('-- My existing configuration\nhl.config({input={follow_mouse=2}})\n')
  plugin=home/'.config/omarchy/plugins'/setup.PLUGIN_ID;plugin.mkdir(parents=True)
  import shutil
  source=Path(__file__).resolve().parents[1]
  shutil.copytree(source/'integration',plugin/'integration')
  shutil.copy2(source/'manifest.json',plugin/'manifest.json')
  shutil.copy2(source/'settings-schema.json',plugin/'settings-schema.json')
  return target,plugin
 def test_round_trip_preserves_user_content_and_preferences(self):
  with tempfile.TemporaryDirectory() as path:
   home=Path(path);target,plugin=self.fixture(home);original=target.read_text()
   setup.configure_files(home,plugin);setup.configure_files(home,plugin)
   self.assertEqual(target.read_text().count(setup.BEGIN),1)
   prefs=home/'.config/omarchy/plugin-settings'/ (setup.PLUGIN_ID+'.json');prefs.write_text('{"fourFingerSensitivity":170}')
   setup.configure_files(home,plugin);self.assertEqual(json.loads(prefs.read_text())['fourFingerSensitivity'],170)
   setup.remove_files(home);self.assertEqual(target.read_text().rstrip(),original.rstrip())
   self.assertFalse((home/'.config/hypr/glide.lua').exists())
   self.assertTrue(list(target.parent.glob('input.lua.glide-backup-*')))
 def test_unknown_loader_is_never_overwritten(self):
  with tempfile.TemporaryDirectory() as path:
   home=Path(path);target,plugin=self.fixture(home);loader=home/'.config/hypr/glide.lua';loader.write_text('-- Someone else owns this file')
   original=target.read_text()
   with self.assertRaises(RuntimeError):setup.configure_files(home,plugin)
   self.assertEqual(target.read_text(),original)
 def test_edited_managed_block_is_preserved(self):
  with tempfile.TemporaryDirectory() as path:
   home=Path(path);target,plugin=self.fixture(home);setup.configure_files(home,plugin)
   target.write_text(target.read_text().replace('require("hypr.glide")','require("hypr.my-glide")'))
   with self.assertRaises(RuntimeError):setup.remove_files(home)
   self.assertIn('my-glide',target.read_text())
if __name__=='__main__':unittest.main()
