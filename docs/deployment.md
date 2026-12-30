# Deployment, step by step

Do [host-install.md](host-install.md) and the "Get the files" step of the [README](../README.md) first.

## 1. Accounts and keys

1. Create free accounts and copy the API key from each: [OTX](https://otx.alienvault.com), [AbuseIPDB](https://www.abuseipdb.com), [VirusTotal](https://www.virustotal.com).
2. Get an API key from one AI provider that Tracecat supports: OpenAI, Anthropic, Gemini, Mistral or OpenRouter. Check its price or free quota first.
3. Store the keys in a password manager. Never put them in a file inside the repository or in a screenshot.

**Check:** you have four keys.

## 2. Create the two Docker networks

```bash
docker network create soar
docker network create --internal --subnet 185.220.101.0/24 lab
```

`soar` connects the platform's tools. `lab` holds the attacker and the victim, and `--internal` means it has no route to the internet.

**Why a public address range in the lab?** Threat intelligence services know nothing about private addresses such as `192.168.x.x`. The attacker container therefore borrows an address from a range known for Tor exit nodes. No packet ever reaches the real owner. To be clear: the address is simulated, the reputation lookup is real.

Before you start, look up `185.220.101.34` on [abuseipdb.com](https://www.abuseipdb.com). If its confidence score is below 50, pick another address in the same `/24` and change `LAB_ATTACKER_IP` in `.env`.

## 3. Wazuh (SIEM)

```bash
cd ~/soar-mini-project/vendor/wazuh-docker/single-node
docker compose -f generate-indexer-certs.yml run --rm generator
docker compose up -d
docker compose ps
```

The first start takes a few minutes. Then open `https://192.168.175.10` in Windows, accept the self-signed certificate, and sign in with `admin` / `SecretPassword`.

These are Wazuh's published default passwords. They are acceptable only because the VM is reachable from your PC alone. To change them, follow [Wazuh's guide](https://documentation.wazuh.com/4.14/deployment-options/docker/changing-default-password.html).

**Check:** the rules and integrations are loaded, and the log shows no configuration error:

```bash
docker compose exec wazuh.manager grep -c '<name>shuffle</name>' /var/ossec/etc/ossec.conf   # expect 3
docker compose exec wazuh.manager grep -c 'rule id="100' /var/ossec/etc/rules/local_rules.xml # expect 2
docker compose exec wazuh.manager grep -E 'ERROR|CRITICAL' /var/ossec/logs/ossec.log | tail
```

## 4. The victim (EDR) and the attacker

### 4.1 Start both machines

Their files are in `lab/`.

```bash
cd ~/soar-mini-project
docker compose --env-file .env -f lab/docker-compose.yml up -d --build
```

### 4.2 Checks

The agent is connected:

```bash
cd ~/soar-mini-project/vendor/wazuh-docker/single-node
docker compose exec wazuh.manager /var/ossec/bin/agent_control -l
```

The lab is isolated:

```bash
docker exec victim curl -m 5 -sS https://example.com || echo "OK: no internet access from the lab"
docker network inspect lab --format 'internal={{.Internal}}'
```

The victim is a container so the lab can be rebuilt from Compose. A container shares the VM's kernel, so this doesn't cover kernel-level monitoring.

## 5. DFIR-IRIS (incident management)

```bash
cd ~/soar-mini-project/vendor/iris-web
docker compose pull
docker compose up -d
grep IRIS_ADM_PASSWORD ~/soar-mini-project/.env
```

Open `https://192.168.175.10:8443` and sign in as `administrator` with that password.

**Check:** the API works, and the severity and customer IDs match the ones used later:

```bash
source ~/soar-mini-project/.env
curl -sk -H "Authorization: Bearer $IRIS_ADM_API_KEY" https://192.168.175.10:8443/manage/severities/list | jq '.data'
curl -sk -H "Authorization: Bearer $IRIS_ADM_API_KEY" https://192.168.175.10:8443/manage/customers/list | jq '.data'
```

This guide expects 2 = Informational, 4 = Medium, 5 = High, 6 = Critical, and customer 1 = IrisInitialClient. If yours differ, change the numbers in the workflows.

## 6. n8n and WF1 (SSH password guessing)

### 6.1 Start n8n and add the credentials

```bash
cd ~/soar-mini-project/n8n && docker compose up -d
```

Open `http://192.168.175.10:5678` and create the owner account. Then add five credentials. Keys belong here only, because n8n encrypts them and leaves them out of workflow exports.

| Credential name | Type | Name / user | Value / password |
|---|---|---|---|
| `OTX` | Header Auth | `X-OTX-API-KEY` | your OTX key |
| `AbuseIPDB` | Header Auth | `Key` | your AbuseIPDB key |
| `VirusTotal` | Header Auth | `x-apikey` | your VirusTotal key |
| `IRIS` | Header Auth | `Authorization` | `Bearer ` followed by `IRIS_ADM_API_KEY` |
| `Wazuh API` | Basic Auth | `wazuh-wui` | `MyS3cr37P450r.*-` (Wazuh's published default) |

### 6.2 Import WF1

Create a workflow, open its **...** menu, choose *Import from file* and take `workflows/n8n/wf1-ssh-password-guessing.json`. On each HTTP Request node, check that the credential with the same name is selected. Save, then click **Publish**: only a published workflow answers on `/webhook/...`.

A source address counts as malicious when AbuseIPDB gives 50 or more, or OTX lists 3 or more pulses. The thresholds are in the *Score* node.

**Check:** send a fake alert. The run should appear under *Executions*, and a case should appear in IRIS.

```bash
docker run --rm --network soar curlimages/curl -s -X POST http://n8n:5678/webhook/wf1-ssh \
  -H 'Content-Type: application/json' \
  -d '{"all_fields":{"id":"test-1","timestamp":"2026-01-01T00:00:00Z","agent":{"id":"001","name":"victim"},"rule":{"id":"5763","description":"TEST"},"data":{"srcip":"185.220.101.34","dstuser":"webadmin"}}}'
```

This also blocks the attacker for real. Undo it, and delete the test case in IRIS:

```bash
docker exec victim iptables -F
```

## 7. WF2 (malicious file)

Import `workflows/n8n/wf2-malicious-file.json` the same way, check the credentials, save and **Publish**. Only the file's hash goes to VirusTotal, never the file.

**Check:** drop a harmless file and look for a run under *Executions*. A brand-new text file is unknown to VirusTotal (HTTP 404), so expect a *suspicious* case and no quarantine.

```bash
docker exec victim bash -c 'echo "hello $(date)" > /tmp/note.txt && mv /tmp/note.txt /srv/uploads/note.txt'
```

## 8. Tracecat and WF3 (AI with human approval)

### 8.1 Free some memory

Tracecat starts many containers. Stop what scenario 3 doesn't need:

```bash
cd ~/soar-mini-project/n8n && docker compose stop
free -h
```

### 8.2 Start Tracecat

```bash
cd ~/soar-mini-project/vendor/tracecat
./env.sh
```

Answer the questions: production mode **y**, `PUBLIC_APP_URL` **`192.168.175.10:8080`**, PostgreSQL SSL **n**, then **your email** as the first user. Then:

```bash
grep -q '^TRACECAT__IMAGE_TAG=' .env && sed -i 's|^TRACECAT__IMAGE_TAG=.*|TRACECAT__IMAGE_TAG=1.6.0|' .env || echo 'TRACECAT__IMAGE_TAG=1.6.0' >> .env
docker compose up -d
docker compose ps
free -h
```

Open `http://192.168.175.10:8080` and sign up with exactly the email you entered.

If the VM runs out of memory, also stop the Wazuh dashboard while you work here: run `docker compose stop wazuh.dashboard` in the Wazuh folder. Start it again for the screenshots.

### 8.3 Connect the AI provider and add the secrets

1. **Organization settings > Agent > Configuration**: click **Connect** on your provider, paste the key, then **Allow** one model. For Gemini, the key's Google project must be allowed to use the API: error 403 "free tier is not available for this project" means it needs billing, or a key from another provider.
   **Free option:** OpenRouter. Create a key at openrouter.ai, connect **OpenRouter** here, and allow a model whose name ends in `:free`. Without buying credits you get 50 free requests a day. This lab was tested with `nvidia/nemotron-3-ultra-550b-a55b:free`.
2. In the workspace's left sidebar, open **Credentials** and create:
   - `iris` with the key `API_KEY` = your `IRIS_ADM_API_KEY`
   - `wazuh` with the keys `USERNAME` = `wazuh-wui` and `PASSWORD` = `MyS3cr37P450r.*-`

### 8.4 Import WF3b first (the response)

On the Workflows page, use **Create new** to import `workflows/tracecat/wf3b-lock-account.yaml`. Set its **alias** to `wf3_lock_account` in the workflow settings, then **Publish**. The alias is not in the file. If you set it after publishing, publish again, or WF3 cannot find this workflow.

### 8.5 Import WF3

Import `workflows/tracecat/wf3-new-account-triage.yaml`. In both AI actions (*Triage* and *Propose lock*), replace `MODEL_NAME` and `MODEL_PROVIDER` by choosing the model you enabled.

`tool_approvals` in *Propose lock* is the human oversight. The agent has one tool, that tool is gated, and Tracecat stops until someone approves it on the **Sessions** page.

### 8.6 Connect Wazuh to WF3

1. **Publish** WF3. Open its webhook trigger, turn it on, allow `POST`, and copy the URL. Treat that URL as a password.
2. Put it in `.env` and reload the manager:

```bash
cd ~/soar-mini-project
nano .env          # set TRACECAT_WEBHOOK_URL=<the URL>
./scripts/fetch.sh
cd vendor/wazuh-docker/single-node && docker compose up -d --force-recreate wazuh.manager
```

**Check:** the real URL is in the manager's configuration, and Git isn't tracking it:

```bash
docker compose exec wazuh.manager grep -c '/webhooks/' /var/ossec/etc/ossec.conf   # expect 1
cd ~/soar-mini-project && git status --short | grep -E '\.env$|vendor' || echo "OK: secrets not tracked"
```
