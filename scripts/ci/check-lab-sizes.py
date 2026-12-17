#!/usr/bin/env python3
"""Fails if the VM size lists drift apart, or if the portal form outputs a parameter the template does not have.

Single source of truth: scripts/lab-requirements.json (regionChecks.hostSizes + liteHostSizes, physicalServerSizes).
Must match: infra/azuredeploy.json @allowed lists and infra/createUiDefinition.json allowedSizes.
"""
import json
import pathlib
import sys

root = pathlib.Path(__file__).resolve().parents[2]
req = json.loads((root / 'scripts/lab-requirements.json').read_text(encoding='utf-8'))['regionChecks']
tpl = json.loads((root / 'infra/azuredeploy.json').read_text(encoding='utf-8'))
ui = json.loads((root / 'infra/createUiDefinition.json').read_text(encoding='utf-8'))['parameters']

errors = []
expected = {
    'hostVmSize': set(req['hostSizes']) | set(req['liteHostSizes']),
    'physicalServerVmSize': set(req['physicalServerSizes']),
}
ui_sizes = {}
for step in ui['steps']:
    for el in step['elements']:
        if el.get('type') == 'Microsoft.Compute.SizeSelector':
            ui_sizes[el['name']] = set(el['constraints']['allowedSizes'])
for param, want in expected.items():
    allowed = set(tpl['parameters'][param].get('allowedValues', []))
    if allowed != want:
        errors.append(f'azuredeploy.json {param} @allowed differs from lab-requirements.json: '
                      f'missing {sorted(want - allowed)}, extra {sorted(allowed - want)}')
    if ui_sizes.get(param) != want:
        got = ui_sizes.get(param, set())
        errors.append(f'createUiDefinition.json {param} allowedSizes differs from lab-requirements.json: '
                      f'missing {sorted(want - got)}, extra {sorted(got - want)}')
    default = tpl['parameters'][param].get('defaultValue')
    if default not in want:
        errors.append(f'{param} default {default} is not in the allowed list')

unknown = sorted(set(ui['outputs']) - set(tpl['parameters']))
if unknown:
    errors.append(f'createUiDefinition.json outputs unknown template parameters: {unknown}')
required = sorted(k for k, v in tpl['parameters'].items() if 'defaultValue' not in v and k not in ui['outputs'])
if required:
    errors.append(f'createUiDefinition.json does not output required parameters: {required}')

for e in errors:
    print(f'::error::{e}')
if errors:
    sys.exit(1)
print(f"OK: {len(expected['hostVmSize'])} host sizes, {len(expected['physicalServerVmSize'])} physical sizes, "
      f"{len(ui['outputs'])} form outputs consistent")
