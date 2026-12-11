"""Install/remove read-only current-matrix instrumentation in a test checkout."""
import argparse
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('action',choices=['apply','remove']);p.add_argument('source',type=Path);a=p.parse_args()
f=a.source/'src/xdisp.c';s=f.read_text();snippet=(Path(__file__).parent/'snapshot.c').read_text();registration='  defsubr (&Snsc_test_current_glyphs);\n'
if a.action=='apply':
 assert 'Snsc_test_current_glyphs' not in s, 'Already instrumented'
 s=s.replace('DEFUN ("current-bidi-paragraph-direction"',snippet+'DEFUN ("current-bidi-paragraph-direction"',1)
 s=s.replace('  defsubr (&Scurrent_bidi_paragraph_direction);',registration+'  defsubr (&Scurrent_bidi_paragraph_direction);',1)
else:
 assert snippet in s and registration in s, 'Instrumentation does not match'
 s=s.replace(snippet,'',1).replace(registration,'',1)
f.write_text(s)
