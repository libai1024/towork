"""Run the same synthetic 16 kHz speech on device builds, without app assets."""
import base64
import gzip
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def main():
    root = Path(__file__).resolve().parent.parent
    corpus = (root / 'test/support/free/capture_corpus.dart').read_text()
    texts = re.findall(r"CaptureSample\(\s*'single',\s*'([^']+)'", corpus)
    if len(texts) != 20 or not sys.argv[1:]:
        sys.exit('Run python3 tool/verify_capture_voice.py <device-id> [<device-id> ...]')
    samples = []
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / 'sample.aiff'
        for text in texts:
            wav.unlink(missing_ok=True)
            subprocess.run(['say', '-v', 'Tingting', '-r', '162', '-o', wav, text], check=True)
            raw = subprocess.check_output(['ffmpeg', '-loglevel', 'error', '-i', wav,
                                           '-ar', '16000', '-ac', '1', '-f', 's16le', '-'])
            if not raw:
                raise ValueError('Empty speech fixture')
            samples.append(base64.b64encode(gzip.compress(raw, mtime=0)).decode())
    # Only the integration-test build receives these synthetic samples.
    with tempfile.NamedTemporaryFile('w', dir=root / 'integration_test', prefix='voice_probe_',
                                     suffix='_test.dart') as source:
        source.write("import 'capture_corpus_test.dart' as corpus;\nvoid main()=>corpus.runCorpus([\n")
        for item in samples:
            source.write(f"'{item}',\n")
        source.write(']);\n')
        source.flush()
        for device in sys.argv[1:]:
            subprocess.run(['flutter', 'test', '--no-pub', '-r', 'expanded', source.name,
                            '-d', device], cwd=root, check=True)


if __name__ == '__main__':
    main()
