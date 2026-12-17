"""MkDocs hooks for the docs site (see mkdocs.yml).

The guides are written for GitHub first. This hook makes the same Markdown work on the site:
  * links that leave docs/ (../README.md, ../scripts/..., ../app) point to the file on GitHub;
  * GitHub alerts (> [!NOTE], > [!TIP], ...) become Material admonitions.
"""
import os
import re

REPO = 'https://github.com/babson44/ModernHotel-Catalyst-Lab'
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))

OUTSIDE = re.compile(r'\]\(\.\./([^)#\s]*)(#[^)\s]*)?\)')
ALERT = re.compile(r'(?m)^> \[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*\n((?:>.*\n?)*)')
KINDS = {'NOTE': 'note', 'TIP': 'tip', 'IMPORTANT': 'info', 'WARNING': 'warning', 'CAUTION': 'danger'}


def _outside(match):
    path, anchor = match.group(1).rstrip('/'), match.group(2) or ''
    kind = 'tree' if os.path.isdir(os.path.join(ROOT, path)) else 'blob'
    return '](%s/%s/main/%s%s)' % (REPO, kind, path, anchor)


def _alert(match):
    body = re.sub(r'(?m)^> ?', '', match.group(2)).rstrip('\n')
    return '!!! %s\n\n%s\n\n' % (KINDS[match.group(1)], '\n'.join('    ' + l if l else '' for l in body.split('\n')))


def on_page_markdown(markdown, page, config, files):
    markdown = OUTSIDE.sub(_outside, markdown)
    return ALERT.sub(_alert, markdown)
