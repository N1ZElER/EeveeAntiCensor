"""Compile the actual staged render path in a temporary C harness."""
import subprocess
import sys
import tempfile
from pathlib import Path


def run(stage, command, seconds):
    print(f'{stage} (timeout {seconds}s)', flush=True)
    try:
        subprocess.run(command, check=True, timeout=seconds)
    except subprocess.TimeoutExpired:
        sys.exit(f'{stage} timed out after {seconds}s. Check the host Clang and AddressSanitizer runtime.')


tests = Path(__file__).resolve().parent
c = Path(sys.argv[1]) / 'Sources/EeveeSpotifyC'
host = (c / 'SpeedPitch/SpeedPitchEngine.m').read_text()
native = (c / 'EAC/EACNative.m').read_text()
render = native[native.index('bool EACReady('):native.index('static void install(')]
end = host.index('} Format;') + len('} Format;')
layout = host[host.rindex('typedef struct {', 0, end):end]
snapshot = host[host.index('static BOOL snapshotFormat('):host.index('static double seconds(')]
engine = host[host.index('static float sg_scratch['):host.index('// whether a buffer')]
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    (path / 'format.inc').write_text(layout + '\n' + snapshot)
    (path / 'render.inc').write_text(render + engine)
    exe = path / 'check-render'
    compiler = ['xcrun', '--sdk', 'macosx', 'clang'] if sys.platform == 'darwin' else ['cc']
    run('Compiling render test', [*compiler, '-std=c11', '-O2', '-fsanitize=address,undefined',
                                  '-I', tmp, '-I', c / 'EAC', tests / 'render.c', c / 'EAC/EACSync.c',
                                  '-lm', '-o', exe], 120)
    run('Running render test', [exe], 30)
