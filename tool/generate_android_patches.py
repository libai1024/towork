#!/usr/bin/env python3
"""Generate and reconstruct exact signed APKs before adding delta metadata."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from hdiff_tools import binaries, digest
from verify_android_artifact import verify_badging


def explicit_bases(paths, release, signer):
    """Select up to three existing installations, including trial builds."""
    if not 1 <= len(paths) <= 3:
        raise ValueError('Choose one to three Android base APKs')
    bases = []
    for apk in paths:
        if not apk.is_file():
            raise ValueError(f'Missing base APK: {apk}')
        badging = subprocess.check_output(
            [str(signer.with_name('aapt')), 'dump', 'badging', str(apk)], text=True)
        version = re.search(r"^package: .*?versionCode='(\d+)' versionName='(\d+\.\d+\.\d+(?:-preview)?)'", badging, re.M)
        if not version:
            raise ValueError(f'Invalid base APK version: {apk}')
        code = int(version[1])
        if not 0 < code < release['versionCode'] or any(base[0] == code for base in bases):
            raise ValueError('Android delta bases must have distinct, older version codes')
        verify_badging(badging, version[2], code)
        certificate = subprocess.check_output(
            [str(signer), 'verify', '--print-certs', str(apk)], text=True)
        fingerprints = re.findall(r'^Signer #\d+ certificate SHA-256 digest: ([0-9a-f]{64})$', certificate, re.M)
        if fingerprints != [release['android']['certSha256']]:
            raise ValueError('Android delta base signer differs from release')
        bases.append((code, digest(apk), apk))
    return bases


def previous_releases(root, release):
    candidates = []
    for previous_file in (root / 'build/releases').glob('*/latest.json'):
        previous = json.loads(previous_file.read_text())
        android = previous['android']
        previous_full = android['full']
        if (previous['versionCode'] >= release['versionCode'] or
                android['certSha256'] != release['android']['certSha256'] or
                android['abi'] != release['android']['abi']):
            continue
        if not re.fullmatch(r'android/towork-\d+\.\d+\.\d+-\d+-arm64\.apk', previous_full['url']):
            continue
        apk = previous_file.parent / previous_full['url']
        if apk.is_file() and apk.stat().st_size == previous_full['size'] and digest(apk) == previous_full['sha256']:
            candidates.append((previous['versionCode'], previous_full['sha256'], apk))
    candidates.sort(reverse=True)
    return candidates[:3]


def generate(root, stage, *, bases=None, signer=None):
    manifest_file = stage / 'latest.json'
    release = json.loads(manifest_file.read_text())
    full = release['android']['full']
    target = stage / full['url']
    if digest(target) != full['sha256']:
        raise ValueError('Target APK checksum mismatch')
    if bases:
        candidates = explicit_bases([Path(path) for path in bases.split(os.pathsep)], release, signer)
    else:
        candidates = previous_releases(root, release)
    if not candidates:
        return
    hdiff, hpatch = binaries(root)
    patches = []
    for code, base_hash, base in candidates:
        name = f'towork-{code}-to-{release["versionCode"]}-{base_hash[:16]}-{full["sha256"][:16]}.hpatch'
        patch = stage / 'android' / name
        subprocess.run([str(hdiff), '-f', '-s-64', '-SD-2m', '-c-zlib', str(base), str(target), str(patch)], check=True)
        if patch.stat().st_size >= full['size']:
            patch.unlink()
            continue
        with tempfile.TemporaryDirectory(prefix='towork-patch-verify-') as temporary:
            rebuilt = Path(temporary) / 'rebuilt.apk'
            subprocess.run([str(hpatch), str(base), str(patch), str(rebuilt)], check=True)
            if rebuilt.stat().st_size != full['size'] or digest(rebuilt) != full['sha256']:
                raise ValueError('Reconstructed APK differs from signed target')
        patches.append({
            'format': 'hdiffpatch',
            'fromVersionCode': code,
            'fromSha256': base_hash,
            'url': 'android/' + name,
            'sha256': digest(patch),
            'size': patch.stat().st_size,
        })
        print(f'Verified delta {code} → {release["versionCode"]}: {patch.stat().st_size} bytes')
    release['android']['patches'] = patches
    manifest_file.write_text(json.dumps(release, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    bases = os.environ.get('TOWORK_ANDROID_DELTA_BASES')
    generate(Path(__file__).resolve().parents[1], Path(sys.argv[1]),
             bases=bases, signer=Path(sys.argv[2]) if bases else None)
