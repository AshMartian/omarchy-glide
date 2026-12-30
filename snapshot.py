#!/usr/bin/env python3
import json,subprocess

def query(command):return json.loads(subprocess.check_output(['hyprctl','-j',command],timeout=3))
try:
 active=query('activeworkspace')
 monitors=query('monitors')
 monitor=next((m for m in monitors if m.get('name')==active.get('monitor')), {})
 print(json.dumps({'clients':query('clients'),'active':active,'origin':{'x':monitor.get('x',0),'y':monitor.get('y',0)}}))
except (OSError,ValueError,subprocess.SubprocessError):print('{}')
