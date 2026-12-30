#!/usr/bin/env python3
"""Build Glide locally and opt in to the four-finger configuration."""
from pathlib import Path
import argparse, datetime, json, os, shlex, shutil, subprocess, sys, time
sys.path.insert(0,str(Path(__file__).resolve().parent))
import settings_integration

PLUGIN_ID='io.github.ashmartian.glide'
BEGIN='-- BEGIN GLIDE (managed by Glide setup)'
END='-- END GLIDE'
BLOCK=BEGIN+'\nrequire("hypr.glide")\n'+END+'\n'
LOADER='-- Glide managed loader\nreturn dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/'+PLUGIN_ID+'/hypr/glide.lua")\n'
DEFAULTS=json.loads((Path(__file__).resolve().parents[1]/'settings-schema.json').read_text())['defaults']

def backup(path):
    if not path.exists():return
    stamp=datetime.datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    shutil.copy2(path,path.with_name(path.name+'.glide-backup-'+stamp))

def configure_files(home,plugin_dir):
    expected=home/'.config/omarchy/plugins'/PLUGIN_ID
    if plugin_dir.resolve()!=expected.resolve():
        raise RuntimeError('Install Glide with omarchy plugin add before configuring gestures. Expected: '+str(expected))
    prepared=settings_integration.plan(home,plugin_dir)
    target=home/'.config/hypr/input.lua'
    if not target.exists():raise RuntimeError('Omarchy input.lua was not found; configure the Lua module manually using README.md.')
    loader=home/'.config/hypr/glide.lua'
    if loader.exists() and loader.read_text()!=LOADER:raise RuntimeError('A different glide.lua already exists; it was left untouched.')
    original=target.read_text()
    if BEGIN in original:
        if original.count(BEGIN)!=1 or original.count(END)!=1 or BLOCK not in original:
            raise RuntimeError('The managed Glide block was edited; review it manually before updating.')
    else:
        backup(target);target.write_text(original.rstrip()+'\n\n'+BLOCK)
    loader.write_text(LOADER)
    prefs=home/'.config/omarchy/plugin-settings'/ (PLUGIN_ID+'.json');prefs.parent.mkdir(parents=True,exist_ok=True)
    try:
        with prefs.open('x') as f:json.dump(DEFAULTS,f,indent=2);f.write('\n')
    except FileExistsError:pass
    print(settings_integration.install(home,plugin_dir,backup,prepared))

def remove_files(home):
    target=home/'.config/hypr/input.lua'
    text=target.read_text() if target.exists() else ''
    if (BEGIN in text or END in text) and (text.count(BEGIN)!=1 or text.count(END)!=1 or BLOCK not in text):
        raise RuntimeError('The Glide block was edited; remove it manually to preserve your changes.')
    settings_integration.remove(home,Path(__file__).resolve().parents[1],backup)
    if BLOCK in text:backup(target);target.write_text(text.replace(BLOCK,''))
    loader=home/'.config/hypr/glide.lua'
    if loader.exists() and loader.read_text()==LOADER:loader.unlink()

def reload_hyprland():
    subprocess.run(['hyprctl','reload'],check=True)
    time.sleep(0.2)
    errors=subprocess.check_output(['hyprctl','configerrors'],text=True).strip()
    if errors and errors.lower()!='ok':raise RuntimeError('Hyprland reported configuration errors after reload: '+errors)

def build(plugin_dir,output):
    required=['c++','pkg-config','hyprctl']
    for command in required:
        if shutil.which(command) is None:raise RuntimeError('Missing dependency: '+command)
    packages=['hyprland','lua5.4','jsoncpp']
    cflags=subprocess.check_output(['pkg-config','--cflags',*packages],text=True)
    libs=subprocess.check_output(['pkg-config','--libs','jsoncpp'],text=True)
    output.parent.mkdir(parents=True,exist_ok=True)
    staged=output.with_name(output.name+'.next-'+str(os.getpid()))
    command=[*shlex.split(os.environ.get('CXX','c++')),'-std=c++26','-O2','-fPIC','-shared','-fno-gnu-unique',*shlex.split(cflags),str(plugin_dir/'native/glide.cpp'),'-o',str(staged),*shlex.split(libs)]
    try:subprocess.run(command,check=True);os.replace(staged,output)
    finally:
        if staged.exists():staged.unlink()
    print('Built '+str(output))

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    group=parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--configure',action='store_true',help='Build, back up input.lua, and claim unmodified four-finger swipes.')
    group.add_argument('--build-only',action='store_true',help='Build without changing Hyprland configuration.')
    group.add_argument('--remove',action='store_true',help='Remove the managed loader and restore your original gesture configuration.')
    parser.add_argument('--output',type=Path,help='Build-only destination for developer/ABI checks.')
    args=parser.parse_args()
    home=Path.home();plugin_dir=Path(__file__).resolve().parents[1];binary=home/'.local/lib/glide/glide.so'
    if args.output and not args.build_only:parser.error('--output requires --build-only')
    if args.remove:
        remove_files(home)
        subprocess.run(['hyprctl','plugin','unload',str(binary)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        reload_hyprland()
        print('Glide gesture configuration removed. Preferences and backups were kept.');return
    if args.configure:
        expected=home/'.config/omarchy/plugins'/PLUGIN_ID
        if plugin_dir!=expected.resolve():raise RuntimeError('First install Glide using omarchy plugin add. See README.md.')
    build(plugin_dir,args.output or binary)
    if args.configure:
        configure_files(home,plugin_dir)
        subprocess.run(['hyprctl','plugin','unload',str(binary)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        subprocess.run(['hyprctl','plugin','load',str(binary)],check=True)
        reload_hyprland()
        print('Glide is ready. Four fingers up opens Mission Control. Three-finger gestures are unchanged.')

if __name__=='__main__':
    try:main()
    except (OSError,RuntimeError,subprocess.CalledProcessError) as error:
        print('Glide setup: '+str(error),file=sys.stderr);sys.exit(1)
