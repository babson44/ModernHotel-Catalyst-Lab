#!/usr/bin/env python3
"""Stamp the same journey bar, "at a glance" table and footer on every guide in docs/.

Each guide gets two generated blocks, delimited by HTML comments (invisible on GitHub and on the docs site):
  <!-- journey:header --> ... <!-- /journey:header -->   right after the H1
  <!-- journey:footer --> ... <!-- /journey:footer -->   at the very end

Edit PAGES below (not the generated blocks), then run:  python scripts/ci/update-docs-nav.py
Use --check in CI to fail when a generated block is out of date.
"""
import io
import os
import re
import sys

DOCS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'docs')

STAGES = [
    ('1 Prepare', '00-prereqs.md'),
    ('2 Deploy', '01-deploy.md'),
    ('3 Discover', '02-discover-appliance.md'),
    ('4 Assess', '04-assess-business-case.md'),
    ('5 Plan waves', '05-wave-planning.md'),
    ('6 Migrate', '05b-execute-waves.md'),
    ('7 Code and AI', '13-code-insights-modernize-cli.md'),
]

RUNBOOK = '05b-execute-waves.md'

# stage: index into STAGES (None = reference page)
# need: which paths need it / whether it's optional
# who: who does the work
# meanwhile: what you can do in parallel (markdown)
# done: the "Done when" sentence (markdown)
# prev / next: (label, file); wave: (label, anchor) for deep dives, used as the "back" link
PAGES = {
    '00-prereqs.md': dict(
        stage=0, need='🟢 Required · paths A, B', who='👤 You',
        meanwhile='Request quota early: increases can take hours',
        done='the preflight Step 0.2 prints **READY** and the checklist at the end of this page is ticked.',
        prev=('Start here', 'START-HERE.md'), next=('00b – Regions and sizes', '00b-regions-and-sizes.md')),
    '00b-regions-and-sizes.md': dict(
        stage=0, need='🟡 Only if Step 0.1 finds no BEST region, or you want another size', who='👤 You',
        meanwhile='–',
        done='you have a **region**, a **host VM size** and a **physical server size** that print **READY**.',
        prev=('00 – Prerequisites', '00-prereqs.md'), next=('01 – Deploy', '01-deploy.md')),
    '01-deploy.md': dict(
        stage=1, need='🟢 Required · paths A, B', who='👤 You click (10 min), ⚙️ Azure builds (2–3 h)',
        meanwhile='[Plenty](START-HERE.md#while-you-wait): Copilot code upgrades (path C), [03b](03b-discover-import.md) import, Foundry project',
        done='`C:\\Lab\\LAB-STATUS.md` on the host shows every phase done, ending with **Finalize**.',
        prev=('00b – Regions and sizes', '00b-regions-and-sizes.md'), next=('01b – What happens, step by step', '01b-what-happens-step-by-step.md')),
    '01b-what-happens-step-by-step.md': dict(
        stage=1, need='📖 Recommended reading while the bootstrap runs', who='⚙️ Automated (you watch)',
        meanwhile='[See the list](START-HERE.md#while-you-wait)',
        done='every check in [section F](#f-how-you-know-its-100-done) passes.',
        prev=('01 – Deploy', '01-deploy.md'), next=('01c – Apps, URLs and sign-ins', '01c-apps-and-access.md')),
    '01c-apps-and-access.md': dict(
        stage=1, need='📖 Reference: keep it open for the rest of the lab', who='👤 You',
        meanwhile='–',
        done='you can open every hotel app from the Hyper-V host and you know where each password is.',
        prev=('01b – What happens, step by step', '01b-what-happens-step-by-step.md'), next=('02 – Discover with the appliance', '02-discover-appliance.md')),
    '02-discover-appliance.md': dict(
        stage=2, need='🟢 Required · paths A, B', who='👤 You (30–45 min), then ⚙️ the appliance collects data',
        meanwhile='Data fills in over hours: do [03b](03b-discover-import.md), [13 Part 2](13-code-insights-modernize-cli.md#part-2--modernize-cli) or path C',
        done='the six hotel servers appear in Catalyst → **Discover**, and software inventory, SQL, web apps and dependencies start filling in.',
        prev=('01c – Apps, URLs and sign-ins', '01c-apps-and-access.md'), next=('03 – Collector (optional)', '03-discover-collector.md')),
    '03-discover-collector.md': dict(
        stage=2, need='🟡 Optional · shows offline discovery', who='👤 You',
        meanwhile='Runs alongside the appliance discovery in [02](02-discover-appliance.md)',
        done='the Collector ZIP is imported into a **second** Catalyst project and its servers show up.',
        prev=('02 – Discover with the appliance', '02-discover-appliance.md'), next=('03b – Import (optional)', '03b-discover-import.md')),
    '03b-discover-import.md': dict(
        stage=2, need='🟡 Optional · shows VMware / CMDB import', who='👤 You',
        meanwhile='Can run **during the bootstrap**: it only needs the Catalyst project',
        done='the imported sample servers appear in the import project.',
        prev=('03 – Collector', '03-discover-collector.md'), next=('04 – Assess', '04-assess-business-case.md')),
    '04-assess-business-case.md': dict(
        stage=3, need='🟢 Required · paths A, B (path A ends here)', who='👤 You + Catalyst',
        meanwhile='For performance-based sizing let discovery run ≥ 1 day; do path C meanwhile',
        done='`GrandAzureHotel` has an assessment and a business case that flags the **end-of-support** servers.',
        prev=('03b – Import', '03b-discover-import.md'), next=('05 – Wave planning', '05-wave-planning.md')),
    '05-wave-planning.md': dict(
        stage=4, need='🟢 Required · path B', who='👤 You + Catalyst',
        meanwhile='Once committed, start the Wave 2 targets: SQL MI takes 1–6 h',
        done='four waves are committed (Wave0-Pilot … Wave3-Rehost) and show **Pending configuration**.',
        prev=('04 – Assess', '04-assess-business-case.md'), next=('05b – Wave runbook', '05b-execute-waves.md')),
    '05b-execute-waves.md': dict(
        stage=5, need='🟢 Required · path B · **the runbook**: the deep dives 06–12 hang off it', who='👤 You + Catalyst + Copilot',
        meanwhile='Run Waves 0 and 1 while SQL MI (Wave 2) is created',
        done='every wave shows **Completed** and each app answers from Azure.',
        prev=('05 – Wave planning', '05-wave-planning.md'), next=('13 – Code insights and Modernize CLI', '13-code-insights-modernize-cli.md')),
    '06-lift-and-shift.md': dict(
        stage=5, need='🟡 Optional deep dive · agentless rehost of any nested server', who='👤 You + Catalyst (replication)',
        meanwhile='Initial replication takes 1–3 h: modernize the apps meanwhile',
        done='a test migration boots in `snet-test-migration`, then the migrated VM runs in `snet-migrated-vms`.',
        wave=('Back to the runbook', ''), next=('06b – Agent-based (Wave 3)', '06b-agent-based-physical.md')),
    '06b-agent-based-physical.md': dict(
        stage=5, need='🟢 Deep dive for **Wave 3** · path B', who='👤 You + Catalyst (replication)',
        meanwhile='Replication takes 1–3 h: work on [14](14-ai-agent-foundry.md) meanwhile',
        done='replication is healthy and the test migration succeeded (cutover optional).',
        wave=('Back to Wave 3', 'wave-3'), next=('07 – SQL → SQL MI (Wave 2)', '07-sql-to-sqlmi.md')),
    '07-sql-to-sqlmi.md': dict(
        stage=5, need='🟢 Deep dive for **Wave 2** · path B', who='👤 You + Catalyst (DMS)',
        meanwhile='SQL MI takes 1–6 h to create: run Waves 0 and 1 meanwhile',
        done='`HotelDb` is online on SQL MI and the hotel app reads from it.',
        wave=('Back to Wave 2', 'wave-2'), next=('08 – .NET → App Service (Wave 2)', '08-dotnet-to-appservice-copilot.md')),
    '08-dotnet-to-appservice-copilot.md': dict(
        stage=5, need='🟢 Deep dive for **Wave 2** · paths B, C (the code part needs no lab)', who='👤 You + GitHub Copilot',
        meanwhile='The Copilot upgrade can start while the lab is still booting',
        done='the upgraded web app runs on App Service.',
        wave=('Back to Wave 2', 'wave-2'), next=('09 – WCF → AKS (Wave 2)', '09-wcf-to-aks.md')),
    '09-wcf-to-aks.md': dict(
        stage=5, need='🟢 Deep dive for **Wave 2** · paths B, C (the code part needs no lab)', who='👤 You + GitHub Copilot',
        meanwhile='AKS takes ~10 min to create: start the Copilot upgrade meanwhile',
        done='the hotel API runs on AKS behind the internal load balancer.',
        wave=('Back to Wave 2', 'wave-2'), next=('10 – Java → Container Apps (Wave 1)', '10-java-to-aca.md')),
    '10-java-to-aca.md': dict(
        stage=5, need='🟢 Deep dive for **Wave 1** · paths B, C (the code part needs no lab)', who='👤 You + GitHub Copilot',
        meanwhile='The Copilot upgrade can start while the lab is still booting',
        done='the loyalty app runs on Container Apps against the PostgreSQL flexible server.',
        wave=('Back to Wave 1', 'wave-1'), next=('11 – PostgreSQL (Wave 1)', '11-postgres-assessment.md')),
    '11-postgres-assessment.md': dict(
        stage=5, need='🟢 Deep dive for **Wave 1** · path B', who='👤 You + Catalyst',
        meanwhile='–',
        done='the `loyalty` database is restored on the flexible server and the loyalty app uses it.',
        wave=('Back to Wave 1', 'wave-1'), next=('12 – Files → Azure Files (Wave 0)', '12-files-to-azure-files.md')),
    '12-files-to-azure-files.md': dict(
        stage=5, need='🟢 Deep dive for **Wave 0** · path B', who='👤 You + Catalyst (Storage Mover)',
        meanwhile='–',
        done='the `hoteldocs` share in Azure matches `\\\\hotel-files\\HotelDocs`.',
        wave=('Back to Wave 0', 'wave-0'), next=('13 – Code insights and Modernize CLI', '13-code-insights-modernize-cli.md')),
    '13-code-insights-modernize-cli.md': dict(
        stage=6, need='🟢 Path C · Part 1 needs discovery, Parts 2–3 need only the code', who='👤 You + GitHub Copilot',
        meanwhile='Parts 2–3 can run while the lab boots',
        done='Catalyst shows **code insights** for the hotel apps and the Modernize CLI ran with the company rulebook.',
        prev=('05b – Wave runbook', '05b-execute-waves.md'), next=('14 – Foundry agent', '14-ai-agent-foundry.md')),
    '14-ai-agent-foundry.md': dict(
        stage=6, need='🟢 Path D · needs the modern API in Azure (from Wave 2, or deployed on its own)', who='👤 You + Microsoft Foundry',
        meanwhile='Create the Foundry project and model deployment early, e.g. during the bootstrap',
        done='the *Grand Azure Concierge* answers a booking question by calling the hotel API.',
        prev=('13 – Code insights and Modernize CLI', '13-code-insights-modernize-cli.md'), next=('Start here (pick another path)', 'START-HERE.md')),
    '99-troubleshooting.md': dict(
        stage=None, need='📖 Reference · use it any time', who='–', meanwhile='–', done=None,
        prev=('Start here', 'START-HERE.md'), next=('Reference', 'reference.md')),
    'reference.md': dict(
        stage=None, need='📖 Reference · use it any time', who='–', meanwhile='–', done=None,
        prev=('Start here', 'START-HERE.md'), next=('99 – Troubleshooting', '99-troubleshooting.md')),
}

H_START, H_END = '<!-- journey:header -->', '<!-- /journey:header -->'
F_START, F_END = '<!-- journey:footer -->', '<!-- /journey:footer -->'


def journey_bar(stage):
    parts = ['🗺️ [Journey](START-HERE.md)']
    for i, (label, target) in enumerate(STAGES):
        parts.append('**%s**' % label if i == stage else '[%s](%s)' % (label, target))
    return ' › '.join(parts)


def header(meta):
    stage = meta['stage']
    if stage is None:
        return '\n'.join([H_START, '<sub>%s</sub>' % journey_bar(stage), H_END])
    stage_txt = '**%s**' % STAGES[stage][0]
    return '\n'.join([
        H_START,
        '<sub>%s</sub>' % journey_bar(stage),
        '',
        '| Stage | Needed for | Who | ⏳ Meanwhile you can |',
        '|---|---|---|---|',
        '| %s | %s | %s | %s |' % (stage_txt, meta['need'], meta['who'], meta['meanwhile']),
        H_END,
    ])


def footer(meta):
    lines = [F_START, '', '---', '']
    if meta.get('done'):
        lines += ['**✅ Done when:** %s' % meta['done'], '']
    if 'wave' in meta:
        label, anchor = meta['wave']
        left = '↩️ [%s](%s%s)' % (label, RUNBOOK, '#' + anchor if anchor else '')
    else:
        left = '⬅️ [%s](%s)' % meta['prev']
    right = '[%s](%s) ➡️' % meta['next']
    lines += [
        '| Previous | | Next |',
        '|:---|:---:|---:|',
        '| %s | 🗺️ [Journey](START-HERE.md) | %s |' % (left, right),
        F_END,
    ]
    return '\n'.join(lines)


# Old hand-written nav tables ("| ← Prev | ... |" or "| Next → | ... |" + separator) and trailing "Next:" lines.
OLD_NAV = re.compile(r'(?m)^\| (?:← (?:Prev|Back)|Next →) \|.*\n\|[-| ]+\|\n\n?')
OLD_NEXT = re.compile(r'(?m)\n(?:Next(?: step)?: \[[^\n]*|Manual steps overview: \[[^\n]*)\n*\Z')


def render(name, text):
    meta = PAGES[name]
    text = re.sub(r'\n?%s.*?%s\n?' % (re.escape(H_START), re.escape(H_END)), '\n', text, flags=re.S)
    text = re.sub(r'\n*%s.*?%s\n*' % (re.escape(F_START), re.escape(F_END)), '\n', text, flags=re.S)
    text = OLD_NAV.sub('', text)
    text = OLD_NEXT.sub('\n', text)
    first, _, rest = text.partition('\n')
    if not first.startswith('# '):
        raise SystemExit('%s: first line must be the H1' % name)
    body = rest.lstrip('\n').rstrip('\n')
    return '%s\n\n%s\n\n%s\n\n%s\n' % (first, header(meta), body, footer(meta))


def main():
    check = '--check' in sys.argv
    stale = []
    for name in PAGES:
        path = os.path.join(DOCS, name)
        with io.open(path, encoding='utf-8') as f:
            old = f.read().replace('\r\n', '\n')
        new = render(name, old)
        if render(name, new) != new:
            raise SystemExit('%s: output is not stable' % name)
        if new != old:
            stale.append(name)
            if not check:
                with io.open(path, 'w', encoding='utf-8', newline='\n') as f:
                    f.write(new)
    if check and stale:
        print('Out of date (run python scripts/ci/update-docs-nav.py): ' + ', '.join(stale))
        sys.exit(1)
    print(('Stale: ' if check else 'Updated: ') + (', '.join(stale) or 'nothing'))


if __name__ == '__main__':
    main()
