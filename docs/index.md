---
hide:
  - navigation
  - toc
---

# ModernHotel Catalyst Lab

**A one-click "on-premises" hotel estate in Azure**, built to be discovered, assessed, planned, migrated and
modernized with **Azure Catalyst** and **GitHub Copilot**, then extended with a **Microsoft Foundry** AI agent.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2Fazuredeploy.json/createUIDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2FcreateUiDefinition.json)

> [!IMPORTANT]
> **Run the preflight before you click Deploy** (5 minutes, two commands in Cloud Shell):
> [README › Step 0](https://github.com/babson44/ModernHotel-Catalyst-Lab#0-run-the-preflight-about-5-minutes-do-not-skip).
> It finds a region and VM sizes your subscription can use and registers what's missing.

![The lab journey in 7 stages](images/lab-journey.png)

## Pick your path

<div class="grid cards" markdown>

-   :material-magnify: **A. Discover and assess**

    ---

    Inventory, dependency map, assessments and an end-of-support business case. Stages 1 → 4.

    [:octicons-arrow-right-24: Start with 00 Prerequisites](00-prereqs.md)

-   :material-truck-fast: **B. Full migration**

    ---

    Path A, then a wave plan and four real migration waves to Azure Files, PostgreSQL, Container Apps, SQL MI, AKS,
    App Service and Azure VMs. Stages 1 → 6.

    [:octicons-arrow-right-24: The 7 stages](START-HERE.md#the-7-stages)

-   :material-robot-outline: **C. Copilot modernization**

    ---

    GitHub Copilot upgrades the legacy .NET and Java code, following a company rulebook. **No lab needed.**

    [:octicons-arrow-right-24: 08 .NET with Copilot](08-dotnet-to-appservice-copilot.md)

-   :material-brain: **D. AI agent**

    ---

    A Foundry agent that books rooms through the modernized hotel API. **No lab needed.**

    [:octicons-arrow-right-24: 14 Foundry agent](14-ai-agent-foundry.md)

</div>

**New here?** Read **[Start here](START-HERE.md)**: the stages, what you can do in parallel while you wait, and the
checklist of every manual step.

## What you'll build

=== "In Azure"

    ![Azure architecture](images/architecture-azure.png)

=== "Inside the Hyper-V host"

    ![The simulated on-premises datacenter](images/architecture-onprem.png)

=== "Migration waves"

    ![The four migration waves](images/wave-plan.png)
