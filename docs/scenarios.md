# Attack scenarios

The three scenarios follow one intrusion: guess a password, bring in a malicious file, then create a hidden administrator. All times are UTC, 30 December 2026.

Attack only the `victim` container. Start n8n for scenarios 1 and 2, and Tracecat for scenario 3.

## 1. SSH password guessing (WF1)

**MITRE ATT&CK:** T1110.001 Brute Force: Password Guessing, tactic TA0006 Credential Access. The attacker tries a list of passwords against one known account.

```bash
docker exec victim iptables -F
docker exec attacker hydra -l webadmin -P /wrong-passwords.txt -t 4 ssh://victim
```

Check the response. Even the correct password no longer works:

```bash
docker exec victim iptables -L INPUT -n
docker exec attacker timeout 10 sshpass -e ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null webadmin@victim id || echo "BLOCKED"
```

**Expected:** rule 5763 fires, WF1 confirms the bad reputation, opens a high-severity case and blocks the address.

**Actual: passed.**

| Time | Event |
|---|---|
| 18:47:23 | hydra starts, 20 wrong passwords |
| 18:47:31 | Wazuh alert, rule 5763, level 10 |
| 18:47:41 | WF1 starts |
| 18:47:56 | Case #14 opened |
| 18:48:16 | Address blocked on the victim |
| 18:48:26 | Case updated with the response, WF1 ends |

AbuseIPDB score 100, OTX 50 pulses. The block came 45 seconds after the alert, too late to stop this short attack (hydra had finished at 18:47:46), but it stopped the next login. The firewall shows the DROP rule three times because the *Block IP* node retried at 18:48:21 and 18:48:26. The Wazuh API was slow to answer: getting its token took 19 seconds.

Evidence: [alert](../evidence/scenario1/wazuh-alert.json), [n8n execution](../evidence/scenario1/n8n-execution.json).

## 2. Malicious file (WF2)

**MITRE ATT&CK:** T1105 Ingress Tool Transfer, tactic TA0011 Command and Control. The attacker copies a file from an outside system to the compromised server.

The file is EICAR, the harmless antivirus test file. It is built from two halves, so this repository never contains it.

```bash
docker exec victim iptables -F
docker exec -i attacker bash <<'EOT'
printf '%s%s' 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-' 'ANTIVIRUS-TEST-FILE!$H+H*' > /tmp/invoice.com
sha256sum /tmp/invoice.com
O="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
sshpass -e scp $O /tmp/invoice.com webadmin@victim:/tmp/invoice.com
sshpass -e ssh $O webadmin@victim 'mv /tmp/invoice.com /srv/uploads/invoice.com && ls -l /srv/uploads'
EOT
```

Check the response:

```bash
docker exec victim ls -l /srv/uploads /var/ossec/quarantine
docker exec victim tail -n 5 /var/ossec/logs/active-responses.log
```

**Expected:** rule 100200 fires, WF2 finds the hash malicious, quarantines the file and opens a case (two branches of the multi-choice).

**Actual: passed.**

| Time | Event |
|---|---|
| 18:49:38 | File uploaded |
| 18:49:39 | Wazuh alert, rule 100200, level 10 |
| 18:49:40 | WF2 starts |
| 18:49:53 | File moved to quarantine |
| 18:50:04 | Case #15 opened and updated, WF2 ends |

VirusTotal 66 detections on the first try, OTX 50 pulses. Quarantine came 14 seconds after the alert. The response log also has two "not found" lines, because the *Quarantine* node retried after the file had moved. The retry loop on VirusTotal was not needed in this run.

Evidence: [alert](../evidence/scenario2/wazuh-alert.json), [n8n execution](../evidence/scenario2/n8n-execution.json).

## 3. Backdoor administrator account (WF3 and WF3b)

**MITRE ATT&CK**

| Technique | Tactic | Why |
|---|---|---|
| T1078.003 Valid Accounts: Local Accounts | TA0003 Persistence | The attacker signs in with the stolen account `webadmin` |
| T1136.001 Create Account: Local Account | TA0003 Persistence | A new account keeps the access |
| T1098.007 Additional Local or Domain Groups | TA0003, TA0004 Privilege Escalation | The new account joins `sudo` |

```bash
docker exec victim iptables -F
U=svc_backup
docker exec attacker sshpass -e ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null webadmin@victim "sudo useradd -m -s /bin/bash -G sudo $U && id $U"
docker exec victim bash -c "echo \"$U:\$(tr -dc a-zA-Z0-9 </dev/urandom | head -c 16)\" | chpasswd"
docker exec victim passwd -S $U      # P = usable password
```

In Tracecat, open **Sessions**, compare the request with the alert, then approve or deny it. Check again with `passwd -S`: `L` means locked. Repeat with another name and make the other decision.

**Expected:** rule 100300 fires and the AI recommends a lock. Nothing changes until the analyst approves. After a denial the account stays usable.

**Actual: passed**, with four accounts.

| Account | Alert | AI risk | AI recommendation | Human decision | Result | Case |
|---|---|---|---|---|---|---|
| `svc_backup` | 18:12:32 | high | lock | approved 18:35:25 | locked 18:35:35 | #10 |
| `svc_audit` | 18:14:22 | medium | monitor | none requested | unchanged | #11 |
| `r00t_support` | 18:17:52 | high | lock | approved 18:36:23 | locked 18:36:27 | #12 |
| `b4ckdoor_adm` | 18:37:03 | high | lock | **denied** 18:44:21 | unchanged, no response sent | #13 |

What the runs showed about the AI (`nvidia/nemotron-3-ultra-550b-a55b:free` through OpenRouter):

- It treated two similar accounts, `svc_backup` and `svc_audit`, differently.
- For `svc_backup` it said that `webadmin` had not created the account. The log on the victim shows that `webadmin` did, through sudo. WF3 does not send that line to the model.
- It took the host name "victim" as a clue, which is an artefact of the lab.

This is why the AI only proposes and a person decides.

Evidence: [alerts](../evidence/scenario3/wazuh-alert.json), [AI sessions](../evidence/scenario3/tracecat-sessions.json), [approvals](../evidence/scenario3/approvals.json), [approval record](../evidence/scenario3/approval.md).

## Shared evidence

- [Response log of the victim](../evidence/active-responses.log)
- [IRIS cases 10 to 15](../evidence/iris-cases.json)

Not exercised in these runs: the "not malicious" path of WF1, and the wait and retry loop of WF2.
