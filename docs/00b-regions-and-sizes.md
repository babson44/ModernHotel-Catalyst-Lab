# 00b – Regions, VM sizes and quota

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › **1 Prepare** › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **1 Prepare** | 🟡 Only if Step 0.1 finds no BEST region, or you want another size | 👤 You | – |
<!-- /journey:header -->

> **Goal:** pick a region and a Hyper-V host size that your subscription can actually use, before you deploy.
> **Time:** 5 min (quota increases can take longer).

The lab isn't tied to one region or one VM size. What limits you is your **subscription**: some sizes are blocked in some regions (`NotAvailableForSubscription`), a region may be out of capacity, or you may not have enough vCPU quota. Microsoft internal / MCAPS subscriptions are often blocked in East US and East US 2.

## 1. Let the preflight choose

In [Azure Cloud Shell](https://shell.azure.com) (PowerShell or Bash), **Step 0.1 – find a region** (read-only):

```bash
git clone --depth 1 https://github.com/babson44/ModernHotel-Catalyst-Lab; cd ModernHotel-Catalyst-Lab
pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion
```

It checks 18 common regions. For each one it reports:
- the first host size that is both available to your subscription and fits your quota;
- the physical server size;
- whether the Catalyst project can live in that region (otherwise it goes to Central US automatically);
- whether the wave targets can be created there (App Service, Container Apps, AKS, SQL MI, PostgreSQL, Storage Mover, DMS).

The regions are then ranked **BEST** (everything works), **OK** (the lab works, but some wave targets are blocked) or **NO** (no host capacity or quota). It finishes by printing a **`Next:`** line with the recommended region and sizes filled in.

| Option | Use it to |
|---|---|
| `-Regions westus2,swedencentral,uksouth` | Check only these regions |
| `-Lite` | Search the 64 GB Lite sizes (E8/D16) |
| `-SkipPhysicalServer` | Ignore the optional physical server (you'll untick it in the form) |
| `-HostVmSize Standard_E16as_v5` | Check one specific host size |

**Step 0.2 – prepare the region:** replace `YOUR_REGION` with a region marked BEST (or OK) in *your* table, then run the line below. It validates the region, picks VM sizes that work there, and registers missing providers and feature flags (free). The `Next:` line printed by Step 0.1 is the same command with your best region filled in.

```bash
pwsh ./scripts/Test-LabPrerequisites.ps1 -Fix -Location YOUR_REGION
```

Add `-Lite` / `-SkipPhysicalServer` if you used them in Step 0.1, or `-HostVmSize <size>` to force one size. Deploy when it prints **READY**, with the region and sizes it shows.

> Wave targets are created in the **lab region** (they join the landing-zone VNet). If the preflight warns that, for example, SQL MI is restricted there, the lab still deploys. You just skip or swap that wave scenario, or pick a region ranked **BEST**.

## 2. Host sizes you can pick

The host must support **nested virtualization**. Every size below does. The portal form only lists these, and greys out the ones that aren't available to you in the region.

| Profile | Sizes | RAM | Notes |
|---|---|---|---|
| **Full (recommended)** | `Standard_E16s_v5` (default), `E16ds_v5`, `E20s_v5`, `E20ds_v5`, `E32s_v5`, `E32ds_v5`, `D32s_v5`, `D32ds_v5` | 128–256 GB | Intel. Validated path. |
| **Full, AMD** | `Standard_E16as_v5`, `E16ads_v5`, `E20as_v5`, `D32as_v5`, `D32ads_v5` | 128–160 GB | Use when Intel ESv5 is blocked or out of quota (different quota family: *Standard EASv5 Family*). Not yet smoke-tested end to end. |
| **Full, older generations** | `Standard_E16s_v4`, `E16ds_v4`, `E16s_v3`, `D32s_v4`, `D32s_v3` | 128 GB | Often available when v5 is not. |
| **Full, v6** ⚠️ | `Standard_E16s_v6`, `E16as_v6`, `D32s_v6`, `D32as_v6` | 128 GB | v6 sizes only boot **Gen2** images with **NVMe** disks. The template switches to the `2022-datacenter-g2` image, the NVMe controller and *Standard* security for you. **Risk:** Hyper-V inside v6 is not yet validated for this lab. Use v6 only if nothing else is available. |
| **Lite (64 GB)** | `Standard_E8s_v5`, `E8as_v5`, `E8s_v6`, `E8as_v6`, `D16s_v5`, `D16as_v5`, `D16s_v6`, `D16as_v6` | 64 GB | All six servers plus the appliance still run. When the host has less than 100 GB, the bootstrap gives the Catalyst appliance **16 GB** (Microsoft's minimum) instead of the usual amount. Discovery and assessment are slower, but every scenario works. The Storage Mover agent (Wave 0) is the tightest fit. Stop other VMs while it runs if needed. |

Physical server (`hotel-legacy-phys`, optional): `Standard_B2ms` (default), `B2s`, `B2s_v2`, `B2as_v2`, `D2s_v5`, `D2as_v5`, `D2s_v4`.

> Why not `*ds_v6`/`*ads_v6`? Their local NVMe temp disk shows up in Windows as a raw disk and would be picked up by the data-disk setup. They're excluded on purpose.

## 3. Quota

| Need | Quota family (example) | vCPUs |
|---|---|---|
| Host, Full | *Standard ESv5 Family* (or EASv5, ESv6, DSv5, ...) | 16 (E16) / 20 / 32 |
| Host, Lite | same families | 8 (E8) / 16 (D16) |
| Physical server | *Standard BS Family* (or BSv2, DSv5) | 2 |
| AKS (Wave 2, optional) | *Standard DSv5 Family* | 8 (2 × D4s_v5) |
| Replication appliance (agent-based, optional) | *Standard DSv5 Family* | 8 (D8s_v5) |
| **Total Regional vCPUs** | | host + 2, plus up to 16 for the waves |

The preflight shows the free vCPUs per family and for the whole region, and suggests sizes that fit if yours does not. To request more: **portal → Quotas → Compute → pick the family and region → New quota request**. Most requests under 50 vCPUs are approved automatically within minutes.

```powershell
az vm list-usage -l <region> -o table        # current usage and limits
az vm list-skus -l <region> --size Standard_E16 --all -o table   # restrictions per size
```

## 4. Common blockers and fixes

| Symptom | Fix |
|---|---|
| `SkuNotAvailable` / size greyed out in the form | Pick another size from the table, or another region (`-FindRegion`). |
| `QuotaExceeded` / `OperationNotAllowed ... exceeding approved ... quota` | Request quota (section 3), or use the Lite or a different family. |
| `SubscriptionNotRegisteredForFeature ... AllowBringYourOwnPublicIpAddress` | Run the preflight with `-Fix`, wait until the feature shows *Registered*, then redeploy. More in [99](99-troubleshooting.md#subscription-not-registered-for-a-feature-or-provider). |
| `MissingSubscriptionRegistration` | Same, `-Fix` registers the providers. |
| `RequestDisallowedByPolicy` | An organisation policy blocks a resource or region. The error names the policy; choose another region or ask your admin. |

<!-- journey:footer -->

---

**✅ Done when:** you have a **region**, a **host VM size** and a **physical server size** that print **READY**.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [00 – Prerequisites](00-prereqs.md) | 🗺️ [Journey](START-HERE.md) | [01 – Deploy](01-deploy.md) ➡️ |
<!-- /journey:footer -->
