"""Reversible integration for IntelligentWolf Settings 1.0.0 (no upstream page API)."""
from pathlib import Path
import json

PLUGIN_ID = 'io.github.ashmartian.glide'
BEGIN = '    // BEGIN GLIDE SETTINGS (managed by Glide setup)'
END = '    // END GLIDE SETTINGS'
BLOCK = BEGIN + '''
    Loader {
      Layout.fillWidth: true
      source: Qt.resolvedUrl("../../../settings-integration/glide/PluginSections.qml")
      onLoaded: { item.theme = page.app.theme; item.category = "pointer" }
    }
''' + END + '\n'
ANCHOR = '    spacing: page.app.theme.s6\n'

def locations(home):
    config = home / '.config/omarchy'
    return (config / 'plugins/intelligentwolf.settings',
            config / 'settings-integration/glide',
            config / 'settings-sections.d' / (PLUGIN_ID + '.json'),
            config / 'plugin-settings' / (PLUGIN_ID + '.integration.json'))

def plan(home, plugin):
    """Validate everything before modifying user files; unsupported hosts use fallback."""
    host, shared, descriptor, status = locations(home)
    if not host.exists(): return None, 'Omarchy Settings is absent; Glide settings will use the fallback panel.'
    try:
        metadata = json.loads((host / 'manifest.json').read_text())
        pointer = host / 'pages/Pointer.qml'
        original = pointer.read_text()
    except (OSError, ValueError): return None, 'Omarchy Settings could not be identified; using the fallback panel.'
    if metadata.get('id') != 'intelligentwolf.settings' or metadata.get('version') != '1.0.0':
        return None, 'This Omarchy Settings version is not supported by the compatibility hook; using the fallback panel.'
    if BEGIN in original or END in original:
        if original.count(BEGIN) != 1 or original.count(END) != 1 or BLOCK not in original:
            raise RuntimeError('The Glide settings hook was edited; it was left untouched.')
        updated = original
    else:
        if original.count(ANCHOR) != 1 or 'id: page' not in original or 'id: column' not in original:
            return None, 'The Settings pointer page has changed; using the fallback panel.'
        updated = original.replace(ANCHOR, ANCHOR + '\n' + BLOCK)
    for source in (plugin / 'integration').glob('*.qml'):
        destination = shared / source.name
        if destination.exists() and destination.read_bytes() != source.read_bytes():
            raise RuntimeError('An existing settings integration file differs; left untouched: ' + str(destination))
    return (pointer, original, updated), 'Glide settings: Omarchy Settings → Mouse and touchpad → Glide.'

def install(home, plugin, backup, prepared=None):
    result, message = prepared if prepared is not None else plan(home, plugin)
    host, shared, descriptor, status = locations(home)
    status.parent.mkdir(parents=True, exist_ok=True)
    if result is None:
        status.write_text(json.dumps({'installed': False}) + '\n')
        return message
    pointer, original, updated = result
    shared.mkdir(parents=True, exist_ok=True)
    for source in (plugin / 'integration').glob('*.qml'):
        (shared / source.name).write_bytes(source.read_bytes())
    schema = json.loads((plugin / 'settings-schema.json').read_text())['schema']
    descriptor.parent.mkdir(parents=True, exist_ok=True)
    descriptor.write_text(json.dumps({'id': PLUGIN_ID, 'name': 'Glide', 'category': 'pointer', 'schema': schema}, indent=2) + '\n')
    if updated != original:
        backup(pointer)
        pointer.write_text(updated)
    status.write_text(json.dumps({'installed': True}) + '\n')
    return message

def remove(home, plugin, backup):
    host, shared, descriptor, status = locations(home)
    pointer = host / 'pages/Pointer.qml'
    if pointer.exists():
        original = pointer.read_text()
        if (BEGIN in original or END in original) and BLOCK not in original:
            raise RuntimeError('The Glide settings hook was edited; remove it manually to preserve your changes.')
        if BLOCK in original:
            backup(pointer)
            pointer.write_text(original.replace('\n' + BLOCK, '').replace(BLOCK, ''))
    descriptor.unlink(missing_ok=True)
    status.unlink(missing_ok=True)
    for source in (plugin / 'integration').glob('*.qml'):
        destination = shared / source.name
        if destination.exists() and destination.read_bytes() == source.read_bytes(): destination.unlink()
    if shared.exists() and not any(shared.iterdir()): shared.rmdir()
