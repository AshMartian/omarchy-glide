import importlib.util, json, tempfile, unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('setup',ROOT/'tools/setup.py')
setup=importlib.util.module_from_spec(spec);spec.loader.exec_module(setup)
integration=setup.settings_integration

class SettingsIntegrationTests(unittest.TestCase):
 def fixture(self,home):
  host,shared,descriptor,status=integration.locations(home)
  (host/'pages').mkdir(parents=True)
  (host/'manifest.json').write_text(json.dumps({'id':'intelligentwolf.settings','version':'1.0.0'}))
  pointer=host/'pages/Pointer.qml'
  pointer.write_text('Item {\n id: page\n ColumnLayout {\n id: column\n'+integration.ANCHOR+'    NavigationSettings { theme: page.app.theme }\n }\n}\n')
  return pointer,shared,descriptor,status
 def test_install_and_remove_preserve_existing_page_and_preferences(self):
  with tempfile.TemporaryDirectory() as tmp:
   home=Path(tmp);pointer,shared,descriptor,status=self.fixture(home);original=pointer.read_text()
   prefs=home/'.config/omarchy/plugin-settings'/(setup.PLUGIN_ID+'.json');prefs.parent.mkdir(parents=True);prefs.write_text('{"fourFingerSensitivity":170,"custom":true}')
   for _ in range(2):integration.install(home,ROOT,setup.backup)
   self.assertEqual(pointer.read_text().count(integration.BEGIN),1)
   self.assertIn('NavigationSettings',pointer.read_text())
   self.assertTrue(json.loads(status.read_text())['installed'])
   self.assertEqual(json.loads(descriptor.read_text())['schema'],json.loads((ROOT/'settings-schema.json').read_text())['schema'])
   self.assertEqual(prefs.read_text(),'{"fourFingerSensitivity":170,"custom":true}')
   integration.remove(home,ROOT,setup.backup)
   self.assertEqual(pointer.read_text(),original)
   self.assertFalse(shared.exists());self.assertFalse(descriptor.exists());self.assertFalse(status.exists());self.assertTrue(prefs.exists())
   self.assertTrue(list(pointer.parent.glob('Pointer.qml.glide-backup-*')))
 def test_missing_host_uses_fallback(self):
  with tempfile.TemporaryDirectory() as tmp:
   home=Path(tmp);integration.install(home,ROOT,setup.backup)
   host,shared,descriptor,status=integration.locations(home)
   self.assertFalse(host.exists());self.assertFalse(shared.exists());self.assertFalse(descriptor.exists());self.assertFalse(json.loads(status.read_text())['installed'])
 def test_unknown_version_or_structure_is_not_modified(self):
  for mode in ['version','structure']:
   with self.subTest(mode=mode),tempfile.TemporaryDirectory() as tmp:
    home=Path(tmp);pointer,shared,descriptor,status=self.fixture(home)
    if mode=='version':(pointer.parents[1]/'manifest.json').write_text('{"id":"intelligentwolf.settings","version":"2.0.0"}')
    else:pointer.write_text('Item { /* redesigned page */ }')
    original=pointer.read_text();integration.install(home,ROOT,setup.backup)
    self.assertEqual(pointer.read_text(),original);self.assertFalse(shared.exists());self.assertFalse(json.loads(status.read_text())['installed'])
 def test_edited_hook_and_integration_are_preserved(self):
  for mode in ['hook','component']:
   with self.subTest(mode=mode),tempfile.TemporaryDirectory() as tmp:
    home=Path(tmp);pointer,shared,descriptor,status=self.fixture(home);integration.install(home,ROOT,setup.backup)
    target=pointer if mode=='hook' else shared/'PluginSections.qml'
    target.write_text(target.read_text().replace('pointer','custom')+'\n// user edit\n');original=target.read_text()
    with self.assertRaises(RuntimeError):integration.plan(home,ROOT)
    self.assertEqual(target.read_text(),original)
 def test_defaults_match_schema(self):
  self.assertEqual(setup.DEFAULTS,json.loads((ROOT/'settings-schema.json').read_text())['defaults'])
  self.assertEqual(setup.DEFAULTS['fourFingerSensitivity'],65)

if __name__=='__main__':unittest.main()
