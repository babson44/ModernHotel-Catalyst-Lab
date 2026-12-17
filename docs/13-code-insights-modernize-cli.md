# 13 – Code insights & the Modernize CLI

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › **7 Code and AI**</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **7 Code and AI** | 🟢 Path C · Part 1 needs discovery, Parts 2–3 need only the code | 👤 You + GitHub Copilot | Parts 2–3 can run while the lab boots |
<!-- /journey:header -->

> **Goal:** connect application **code** to the Catalyst inventory (**code insights**), and drive modernization at portfolio scale with the **Modernize CLI** / Copilot CLI agent, governed by a **rulebook** and **custom skills**.
> **Time:** 45–60 min.
> **Product:** Azure Catalyst (formerly Azure Migrate) + GitHub Copilot modernization.

## Feature status

| Capability | Status |
|---|---|
| Code insights in Catalyst (via GitHub Copilot modernization) | **Preview** – Learn: *Add code insights by using GitHub Copilot modernization (preview)* |
| Modernize CLI / GitHub Copilot modernization agent | Verify on Learn (quickstart: *Install and use the GitHub Copilot modernization agent*) |
| Copilot CLI plugin `microsoft/github-copilot-modernization` | Verify |

## Part 1 – Code insights in Catalyst

Code insights enrich a discovered web app (e.g. hotel-web) with a code scan report produced by GitHub Copilot modernization.

1. Fork this repo (or use your own) – the code lives in `app/legacy-dotnet` and `app/legacy-java`.
2. Catalyst project → **Discover → Web apps** → hotel-web → **Code insights** → **Add** (verify labels).
3. Create a connection:

| Field | Value |
|---|---|
| Connection name | `grand-azure-hotel-github` |
| GitHub repository URL | `https://github.com/<you>/ModernHotel-Catalyst-Lab` – Catalyst creates an **issue** here to request the code scan report |

4. Follow the issue: the report is generated with GitHub Copilot modernization and **uploaded to the issue**; Catalyst picks it up (if the portal offers a *download config file* step instead, place that file in the repo as instructed – this lab plan expected a config file; verify current flow).
5. Back in Catalyst, the web app shows code-level findings next to the infrastructure assessment.

📸 *Screenshot placeholder: hotel-web in Catalyst with Code insights tab listing .NET Framework 4.8 / System.Web findings.*

## Part 2 – Modernize CLI

### A. Install & configure

1. Prereqs: `gh` **≥ 2.45** signed in (`gh auth login`), Copilot licence.
2. Install the Modernize CLI per the Learn quickstart (*Install and use the GitHub Copilot modernization agent*).
3. Portfolio URL (where results are published) – any of:
   - `%USERPROFILE%\.modernize\config.json` → `{ "portfolio_url": "https://github.com/<org>/<portfolio-repo>" }`
   - repo `.github/modernize/config.json` (provided in this repo – edit the URL)
   - env `MODERNIZE_PORTFOLIO_URL`

### B. Assess

```bash
cd app/legacy-dotnet
modernize assess
```

### C. Rulebook (company governance)

The repo ships `.github/modernize/rulebook/agent-rulebook.md`. Turn it into a shared rulebook:

```bash
modernize rulebook create --file-path ./.github/modernize/rulebook/agent-rulebook.md \
  --push-git-url https://github.com/<org>/modernize-rulebooks
```

Generates `charter.md`, `targets.md`, `policies.md` and pushes them so every team's agent applies the same rules (target .NET/Java versions, managed identity only, observability, naming).

### D. Plan & execute

```bash
modernize plan create "Upgrade HotelLegacy.Web to .NET 10 and prepare it for Azure App Service using managed identity"
# -> .github/modernize/modernization-plan/
modernize plan execute
```

Review the generated plan files before executing; commit on a branch and open a PR.

### E. Custom skills

Skills live in `.github/skills/<name>/SKILL.md` and are picked up by the agent:

| Skill | What it enforces |
|---|---|
| `.github/skills/hotel-observability/SKILL.md` | OpenTelemetry + Application Insights conventions |
| `.github/skills/hotel-managed-identity/SKILL.md` | Passwordless SQL / PostgreSQL / Key Vault |

Add your own: create `.github/skills/<your-skill>/SKILL.md` with a short description + instructions.

## Part 3 – Copilot CLI agent

```bash
copilot plugin install microsoft/github-copilot-modernization   # verify plugin command syntax
copilot --agent=github-copilot-modernization:modernize
```

Example prompt: *"Assess app/legacy-java, apply the rulebook, and create a plan to upgrade to Java 21 / Spring Boot 3 for Azure Container Apps."*

## Expected result

Code insights visible in Catalyst; a rulebook repo with `charter.md`/`targets.md`/`policies.md`; a modernization plan under `.github/modernize/modernization-plan/` executed into a PR.

## Cleanup

Delete the temporary branches/issues; no Azure cost.

## Learn

- *Add code insights by using GitHub Copilot modernization (preview)* – [search Learn](https://learn.microsoft.com/search/?terms=Add%20code%20insights%20GitHub%20Copilot%20modernization)
- *Quickstart: Install and use the GitHub Copilot modernization agent* – [search Learn](https://learn.microsoft.com/search/?terms=Install%20and%20use%20the%20GitHub%20Copilot%20modernization%20agent)

<!-- journey:footer -->

---

**✅ Done when:** Catalyst shows **code insights** for the hotel apps and the Modernize CLI ran with the company rulebook.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [05b – Wave runbook](05b-execute-waves.md) | 🗺️ [Journey](START-HERE.md) | [14 – Foundry agent](14-ai-agent-foundry.md) ➡️ |
<!-- /journey:footer -->
