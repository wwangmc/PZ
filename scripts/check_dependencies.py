#!/usr/bin/env python3
"""Inspect the bundled arm64 frameworks; never downloads or replaces libraries."""
import argparse
import pathlib
import re
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument('--openssl', type=pathlib.Path, help='optional candidate openssl framework binary')
args = parser.parse_args()
alt = root / 'Resources/Frameworks/AltSign.framework/AltSign'
openssl = args.openssl or root / 'Resources/Frameworks/openssl.framework/openssl'

def run(*cmd):
    return subprocess.check_output(cmd, text=True, stderr=subprocess.STDOUT)

print('AltSign:', alt)
print(run('file', str(alt)).strip())
print(run('otool', '-L', str(alt)))
required = set(re.findall(r'\b(_\w+) \(from openssl\)', run('nm', '-m', str(alt))))
print('OpenSSL required symbols:', len(required))
if not openssl.is_file():
    print('MISSING:', openssl)
    print('The UI and preview mode can run. Live mode cannot load AltSign yet.')
    sys.exit(2)
print(run('file', str(openssl)).strip())
archs = run('lipo', '-archs', str(openssl)).split()
if 'arm64' not in archs:
    print('ERROR: candidate lacks arm64')
    sys.exit(1)
defined = set(re.findall(r'\b(_\w+)$', run('nm', '-arch', 'arm64', '-gU', str(openssl)), re.M))
missing = sorted(required - defined)
print('Missing required symbols:', missing)
print('Candidate dependent libraries:')
print(run('otool', '-L', str(openssl)))
if missing:
    sys.exit(1)
print('Exported symbol check passed. Device loading and iOS API compatibility still require runtime verification.')
