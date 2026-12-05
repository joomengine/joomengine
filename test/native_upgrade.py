#!/usr/bin/env python3
"""Exercise the saved site in the installed package's disposable CI user profile."""

import argparse
import json
import os
from pathlib import Path
import uuid

from native_smoke import exercise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('phase', choices=['prepare', 'restore'])
    phase = parser.parse_args().phase
    work = Path(os.environ['XDG_RUNTIME_DIR']) / 'package-upgrade'
    profile = Path(os.environ['XDG_DATA_HOME']) / 'JoomEngine'
    state = work / 'site.json'
    binary = Path('/out/qa/joomengine')

    if phase == 'prepare':
        # The installed desktop has already launched and created this profile.
        if not (profile / 'browser').is_dir():
            raise RuntimeError(f'The installed desktop did not create {profile}/browser')
        work.mkdir()
        identifier = str(uuid.uuid4())
        exercise(binary, work, identifier, 'write', profile=profile)
        key = exercise(binary, work, identifier, 'import', native_chooser=True, profile=profile)
        state.write_text(json.dumps({'marker': identifier, 'workspace': key}), encoding='utf-8')
    else:
        saved = json.loads(state.read_text(encoding='utf-8'))
        exercise(binary, work, saved['marker'], 'restore', import_key=saved['workspace'], profile=profile)
        print('Verified the saved Joomla file and MariaDB row after the package upgrade.')


if __name__ == '__main__':
    main()
