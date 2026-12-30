# SOAR mini-project

A small Security Orchestration, Automation and Response platform. It detects an attack, checks it against threat intelligence, opens a case and responds, with a human decision before any response that could hurt a real user.

Course: SOAR, Dr. Salah Gontara, 2026-2027.

![Architecture](diagrams/architecture.png)

## Components

| Role | Tool | Version |
|---|---|---|
| EDR | Wazuh agent on the `victim` container | 4.14.12 |
| SIEM | Wazuh | 4.14.12 |
| Conventional SOAR | n8n, WF1 and WF2 | 3.7.6 |
| AI-augmented SOAR | Tracecat, WF3 and WF3b | 1.6.0 |
| Enrichment | OTX, AbuseIPDB, VirusTotal | public APIs |
| Incident management | DFIR-IRIS (equivalent to TheHive) | 2.4.29 |

## Workflows

| Workflow | Trigger | What it does | Files |
|---|---|---|---|
| WF1 | Wazuh rule 5763, SSH password guessing | Checks the address with OTX and AbuseIPDB, opens a case, blocks the address | [export](workflows/n8n/wf1-ssh-password-guessing.json), [BPMN](diagrams/wf1.bpmn), [image](diagrams/wf1.png) |
| WF2 | Rule 100200, new file in the upload folder | Checks the hash with OTX and VirusTotal, quarantines the file, opens a case | [export](workflows/n8n/wf2-malicious-file.json), [BPMN](diagrams/wf2.bpmn), [image](diagrams/wf2.png) |
| WF3 | Rule 100300, new local account | AI analysis, case, then a proposal to lock the account that waits for a human | [export](workflows/tracecat/wf3-new-account-triage.yaml), [BPMN](diagrams/wf3.bpmn), [image](diagrams/wf3.png) |
| WF3b | WF3, after approval | Locks the account and records it in the case | [export](workflows/tracecat/wf3b-lock-account.yaml), [BPMN](diagrams/wf3b.bpmn), [image](diagrams/wf3b.png) |

WF1 and WF2 use eight workflow patterns: Sequence, Parallel Split, Synchronization, Exclusive Choice, Simple Merge, Multi-Choice, Structured Synchronizing Merge and Structured Loop. Each is marked in the BPMN diagrams.

## Results

All three scenarios ran on 30 December 2026. Details, commands and MITRE ATT&CK mapping are in [docs/scenarios.md](docs/scenarios.md).

| Scenario | ATT&CK | Outcome |
|---|---|---|
| 1. SSH password guessing | T1110.001 | Address blocked 45 s after the alert |
| 2. Malicious file (EICAR test file) | T1105 | File quarantined 14 s after the alert |
| 3. Backdoor administrator account | T1078.003, T1136.001, T1098.007 | Approved: locked 10 s after the approval. Denied: nothing changed |

## Deploy it

You need a computer with 16 GB of RAM, VMware Workstation, about 80 GB of disk, and free API keys for OTX, AbuseIPDB, VirusTotal and one AI provider.

1. Prepare the virtual machine: [docs/host-install.md](docs/host-install.md). This covers everything installed on the host itself.
2. Get the files, inside the virtual machine:

```bash
git clone https://github.com/mohamed-ali-azouzi/soar-mini-project.git ~/soar-mini-project
cd ~/soar-mini-project
cp .env.example .env
sed -i "s|^LAB_PASSWORD=.*|LAB_PASSWORD=$(openssl rand -hex 8)|" .env
sed -i "s|^IRIS_ADM_PASSWORD=.*|IRIS_ADM_PASSWORD=$(openssl rand -hex 12)|" .env
sed -i "s|^IRIS_ADM_API_KEY=.*|IRIS_ADM_API_KEY=$(openssl rand -hex 32)|" .env
chmod 600 .env
./scripts/fetch.sh
```

`fetch.sh` downloads the official Compose files at fixed versions into `vendor/` and adds the settings from this repository.

3. Start each part, enter the credentials and import the workflows: [docs/deployment.md](docs/deployment.md).
4. Run the tests: [docs/scenarios.md](docs/scenarios.md).

After a reboot, `scripts/start.sh n8n`, `tracecat` or `both` starts the platform again and waits until each part answers. n8n and Tracecat fit in memory together, but do not run an attack in `both` mode: in a test, n8n answered too slowly for Wazuh's fixed 10-second limit and the alert was lost. The platform is also slow in the first minutes after a start (WF1 took 2 min 15 s instead of 46 s), so run one test attack before a demo. `scripts/start-lab.ps1` does the same from Windows and also starts the virtual machine. It must sit next to the `.vmx` file, and its first lines hold the address and file name to adapt.

## Folders

| Folder | Content |
|---|---|
| `wazuh`, `iris`, `tracecat`, `n8n`, `lab` | Compose files, detection rules and configuration |
| `workflows` | n8n JSON and Tracecat YAML exports |
| `diagrams` | Architecture and BPMN 2.0 files |
| `docs` | Host installation, deployment and scenarios |
| `evidence` | Alerts, execution traces, approvals, response log and cases of the real runs |
| `screenshots` | Screens of the deployment and of each scenario |

## Safety

- Run it only in an isolated lab that you own. The attacker and the victim sit on an internal Docker network with no internet access.
- The attacker's address, 185.220.101.34, is simulated so that threat intelligence has something to say about it. No packet reaches its real owner.
- Keys and passwords live in `.env`, which Git ignores, and in the encrypted credential stores of n8n and Tracecat. Tokens in the evidence are replaced by `REDACTED`.
- The Wazuh passwords in the documentation are the published defaults. Change them before any use outside a lab.
