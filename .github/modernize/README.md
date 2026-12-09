# `.github/modernize` – Modernize CLI configuration

This folder holds the repository configuration for the GitHub Copilot modernization agent (`modernize`
CLI). The lab uses it in [docs/13-code-insights-modernize-cli.md](../../docs/13-code-insights-modernize-cli.md).

| Path | Purpose |
|---|---|
| `config.json` | Points the CLI at the organization's **portfolio (rulebook) repository**. |
| `rulebook/agent-rulebook.md` | Source document for the Grand Azure Hotel rulebook (charter, targets, policies). |
| `modernization-plan/` | Created by `modernize plan create` (`plan.md`, `rulebook-compliance.md`, `.metadata/tasks.json`). Not committed in this template. |

## `config.json`

```json
{
  "portfolio_url": "https://github.com/<org>/modernize-rulebooks"
}
```

`portfolio_url` is the Git URL of the repository that contains the generated rulebook (`charter.md`,
`targets.md`, `policies.md`). Replace `<org>` with your GitHub organization or user. When it is set,
`modernize plan create` fetches the rulebook automatically and adds a rulebook compliance report to the plan.

### Where the CLI looks for the setting

You can set the portfolio URL in three places. The first one found wins:

1. **Environment variable** `MODERNIZE_PORTFOLIO_URL`
   ```powershell
   $env:MODERNIZE_PORTFOLIO_URL = "https://github.com/<org>/modernize-rulebooks"   # PowerShell
   ```
   ```bash
   export MODERNIZE_PORTFOLIO_URL="https://github.com/<org>/modernize-rulebooks"   # bash
   ```
2. **User configuration** – `%USERPROFILE%\.modernize\config.json` on Windows,
   `~/.modernize/config.json` on Linux/macOS (same JSON as above). Good for a personal default across repos.
3. **Repository configuration** – this file, `.github/modernize/config.json`. Good for teams: everyone who
   clones the repo uses the same rulebook.

## Create the rulebook repository (once per organization)

Prerequisites: the `modernize` CLI, GitHub CLI **2.45.0 or later**, `gh auth login`.

```bash
gh repo create <org>/modernize-rulebooks --private
cd .github/modernize/rulebook
modernize rulebook create --file-path ./agent-rulebook.md --push-git-url https://github.com/<org>/modernize-rulebooks
```

The CLI converts `agent-rulebook.md` into `charter.md`, `targets.md` and `policies.md` and pushes them to
the repository. Edit those files (or `agent-rulebook.md` and run the command again) to change the rules.

## Use the rulebook in a plan

```bash
modernize plan create "Modernize the loyalty service to Java 21 and Azure Container Apps"
modernize plan execute
```

Check `.github/modernize/modernization-plan/rulebook-compliance.md` for policy violations, and
`.metadata/tasks.json` for the custom skills (`hotel-observability`, `hotel-managed-identity` from
`.github/skills/`) the plan picked up.
