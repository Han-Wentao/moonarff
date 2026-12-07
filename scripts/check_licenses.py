#!/usr/bin/env python3
"""Offline bundled license gate for a source tree or an actual MoonCakes ZIP.

Pin the full OpenJDK jdk-17.0.2-ga CLDR v39 notice (including Terms of Use),
blob 2f21c45c2fe6638ec16e36cb7766467ed35c22b9. Not a legal audit by itself.
"""
import argparse
import hashlib
import io
from pathlib import Path, PurePosixPath
import sys
import zipfile
NOTICE = 'LICENSES/Unicode-CLDR-39.md'
NOTICE_SHA = 'f2bd33ded550a05d59e8f659416ef382490504548d846e6388b1dffd273aa077'
ROOT = Path(__file__).resolve().parent.parent
REQUIRED = {
 'THIRD_PARTY_NOTICES.md': ('CLDR v39','Unicode-DFS-2016',NOTICE,'date_named_zones','date_zone_rule_names'),
 'SOURCES.md': ('CLDR v39',NOTICE,'THIRD_PARTY_NOTICES.md'),
 'README.md': ('THIRD_PARTY_NOTICES.md',NOTICE),
 'date_zone.mbt': ('Copyright','1991-2021 Unicode, Inc.',NOTICE,'THIRD_PARTY_NOTICES.md'),
 'date_zone_rules.mbt': ('Copyright','1991-2021 Unicode, Inc.',NOTICE,'THIRD_PARTY_NOTICES.md'),
 'scripts/generate_zone_rules.py': ('1991-2021 Unicode, Inc.',NOTICE,'THIRD_PARTY_NOTICES.md'),
 'moon.mod': ('license = "Apache-2.0 AND Unicode-DFS-2016"',),
 'LICENSE': ('Apache License','Version 2.0, January 2004'),
}
def problems(files):
 errors=[]
 if NOTICE not in files: errors.append('missing full CLDR notice: '+NOTICE)
 elif hashlib.sha256(files[NOTICE]).hexdigest()!=NOTICE_SHA: errors.append('CLDR notice differs from pinned upstream bytes')
 for name,markers in REQUIRED.items():
  if name not in files: errors.append('missing attribution file: '+name); continue
  try: text=files[name].decode('utf-8')
  except UnicodeDecodeError: errors.append('invalid UTF-8: '+name); continue
  for marker in markers:
   if marker not in text: errors.append(name+': missing required attribution '+marker)
 return errors

def read_tree(root):
 return {n:(root/n).read_bytes() for n in [NOTICE]+list(REQUIRED) if (root/n).is_file()}

def read_zip(path):
 files={}
 with zipfile.ZipFile(path) as archive:
  for entry in archive.infolist():
   name=entry.orig_filename
   if '\\' in name or name.startswith('/') or '..' in PurePosixPath(name).parts: raise ValueError('unsafe archive path')
   if entry.is_dir(): continue
   if name in files: raise ValueError('duplicate archive path')
   if entry.file_size>32*1024*1024: raise ValueError('archive member too large')
   files[name]=archive.read(entry)
 return files

def self_test(files):
 assert not problems(files), 'invalid baseline'
 count=0
 for name in [NOTICE]+list(REQUIRED):
  changed=dict(files); del changed[name]
  assert problems(changed), 'missing file accepted: '+name
  count+=1
 changed=dict(files); changed[NOTICE]+=b'\nmodified\n'
 assert problems(changed), 'modified notice accepted'
 count+=1
 for name,markers in REQUIRED.items():
  for marker in markers:
   changed=dict(files); changed[name]=files[name].replace(marker.encode('utf-8'),b'REMOVED')
   assert problems(changed), 'missing attribution accepted: '+name
   count+=1
 data=io.BytesIO()
 with zipfile.ZipFile(data,'w') as archive:
  for name,value in files.items(): archive.writestr(name,value)
 data.seek(0); assert not problems(read_zip(data)), 'valid ZIP rejected'; count+=1
 for name in ('../escape','/absolute','bad\\path'):
  data=io.BytesIO()
  with zipfile.ZipFile(data,'w') as archive: archive.writestr(name,b'x')
  # ZipInfo normalizes Windows backslashes on write; construct that raw ZIP explicitly.
  if '\\' in name:
   data = io.BytesIO(data.getvalue().replace(name.replace('\\', '/').encode(), name.encode()))
  data.seek(0)
  try: read_zip(data)
  except ValueError: count+=1
  else: raise AssertionError('unsafe ZIP accepted')
 print('License gate self-tests passed: '+str(count))

def main():
 parser=argparse.ArgumentParser(description=__doc__)
 parser.add_argument('--root',type=Path,default=ROOT)
 parser.add_argument('--zip',type=Path)
 parser.add_argument('--self-test',action='store_true')
 args=parser.parse_args()
 try:
  files=read_zip(args.zip) if args.zip else read_tree(args.root)
  errors=problems(files)
  if errors:
   for error in errors: print('FAIL: '+error,file=sys.stderr)
   return 1
  if args.self_test: self_test(files)
  print('License attribution PASS: '+str(args.zip or args.root)); return 0
 except (OSError,ValueError,zipfile.BadZipFile,AssertionError) as error:
  print('FAIL: '+str(error),file=sys.stderr); return 1
if __name__=='__main__': sys.exit(main())
