# Troubleshooting Runbook

Real-world failure scenarios for this AWS environment — documented the way a support engineer
documents a resolved ticket. Each entry follows the same structure:
**Symptom → Diagnosis → Root Cause → Fix → Prevention.**

> **About this doc:** The scenarios under **"Resolved tickets"** actually happened while building
> this project and were diagnosed and fixed live — the error text and commands are real.
> **Scenario 1** is an *illustrative template* (a classic security-group failure) kept as a
> formatting reference; it becomes a real entry once the security group is deliberately broken in
> the break/fix phase. The **"Planned scenarios"** at the end are stubs to fill in during the
> deliberate-break phase.

---

## Scenario 1 — Can't connect / SSH to the EC2 instance  *(illustrative template)*

**Severity:** High (cannot access the server)
**Affected component:** EC2 web tier / VPC security group

### Symptom
After `terraform apply` succeeded and the instance shows as `running`, SSH hangs and then times out:
```
$ ssh -i my-key.pem ec2-user@<PUBLIC_IP>
ssh: connect to host <PUBLIC_IP> port 22: Operation timed out
```

### Diagnosis
Worked from "is it reachable at all?" outward, ruling out one layer at a time:
1. Confirmed the instance is `running` with a public IP (`aws ec2 describe-instances`) — so the box is up; the problem is network access.
2. A **timeout** (not "connection refused") points to a firewall dropping the packet — in AWS that means a security group / NACL / routing issue.
3. Inspected the SG inbound rules (`aws ec2 describe-security-groups`) — no inbound rule for port 22.
4. Cross-checked `compute.tf` — the `ingress` block was missing the SSH rule.

### Root Cause
The web security group had no inbound rule for port 22, so AWS silently dropped SSH traffic
(timeout rather than refusal). A config gap in `terraform/compute.tf`, not an OS/SSH problem.

### Fix
Added the missing inbound rule, scoped to a single IP (not `0.0.0.0/0`), then `terraform apply`.

### Prevention / Lessons
- **Timeout vs. "connection refused":** timeout = firewall/SG/routing; refused = reachable but nothing listening.
- Scope SSH to a specific IP, never the whole internet.

---

# Resolved tickets (really happened)

## Scenario 2 — AWS CLI authenticating with the wrong values after `aws configure`

**Severity:** Medium (blocks all CLI/Terraform work)
**Affected component:** AWS CLI credentials / local config

### Symptom
After running `aws configure`, the CLI behaved wrong. Two distinct mistakes surfaced:
- A region value (`ca-central-1`) had been entered at the **Default output format** prompt instead of the region prompt.
- On a later attempt, the **Access Key ID** had been pasted into *both* the key-ID and the secret-key prompts.

### Diagnosis
Inspected what was actually stored instead of guessing:
```
aws configure list
```
- First pass: `output` held a region string instead of `json`.
- Second pass: `access_key` and `secret_key` both ended in the **same four characters** (`...6PNH`) — a red flag, since the ID and secret are different strings and should never match.

### Root Cause
`aws configure` asks four questions in a fixed order (Key ID → Secret → Region → Output format).
It's easy to lose your place and put the right value in the wrong field. The duplicated tail
confirmed the same value had been pasted into two prompts.

### Fix
Re-ran `aws configure`, each value in its correct slot (Enter keeps an existing value), then verified end-to-end:
```
aws sts get-caller-identity   # returned the expected Account + :user/Project-Admin ARN
```

### Prevention / Lessons
- **Read the config, don't assume it** — `aws configure list` shows exactly what's stored.
- **Two values that should differ but are identical = a paste error.** Matching tails are a fast tell.
- Access Key ID starts with `AKIA` and is short; the secret is a long random string — they should never look alike.

---

## Scenario 3 — Exposed credentials → rotate as incident response

**Severity:** High (potential account compromise)
**Affected component:** IAM access key / EC2 SSH key pair

### Symptom
A secret value left the local machine (pasted into an external tool). Any secret that leaves the machine must be treated as compromised.

### Diagnosis
No diagnosis in the usual sense — exposure is a known-bad event. The judgment is impact + correct
response: a leaked AWS secret can be used by anyone who finds it (bots scrape for leaked keys within
minutes), so assume it is public.

### Root Cause
A secret was shared outside its trust boundary.

### Fix
- **IAM access key:** IAM → Users → *Project-Admin* → Security credentials → **Deactivate** then **Delete** → **Create access key** (CLI use case) → repoint with `aws configure`.
- **SSH private key:** delete the key pair locally and in AWS, recreate it, and `terraform apply -replace` the instance so it bakes in the new public key.

### Prevention / Lessons
- Secrets never go into chats, tickets, screenshots, or Git.
- Rotation (delete + recreate) is the standard response to exposure — don't try to "un-leak" it.
- Defense in depth helped: SSH was already scoped to one IP, so the blast radius was small — rotated anyway.

---

## Scenario 4 — "You need permissions" on the Billing console despite AdministratorAccess

**Severity:** Medium (blocks billing setup)
**Affected component:** IAM / AWS account billing settings

### Symptom
Signed in as an IAM user with `AdministratorAccess`, opening the Billing/Budgets console returned:
```
You don't have permission to access billing information for this account.
```

### Diagnosis
The "need permissions" error had appeared on several actions, suggesting one shared cause. The error
itself listed the two conditions that must both be true: (1) the account must *allow* IAM users to
access billing, and (2) the user needs billing permissions. Condition (2) was satisfied (admin), so
condition (1) was the suspect.

### Root Cause
`AdministratorAccess` does **not** automatically include the Billing console. AWS gates billing
behind a separate **account-level** switch — "IAM user and role access to Billing information" —
which is **off by default**. Until root turns it on, even a full admin IAM user is denied.

### Fix
- Did billing tasks **as the root user** (never blocked by IAM), **or**
- As root: Account settings → **Activate IAM Access** to billing → the admin user can then see it.

### Prevention / Lessons
- "Access denied" is always two questions: **who am I acting as**, and **what is that identity allowed to do** — including account-level toggles, not just the attached policy.
- Repeated identical errors across different actions usually trace to a single root cause.

---

## Scenario 5 — `terraform plan` fails: "Invalid number literal" and "Reference to undeclared resource"

**Severity:** Blocks deployment
**Affected component:** Terraform configuration (`variables.tf`, `iam.tf`)

### Symptom
Two errors in sequence:
```
Error: Invalid number literal
  on variables.tf line 2, in variable "my_ip_cidr":
   2:   description = 99.252.7.210/32
```
then, after fixing that:
```
Error: Reference to undeclared resource
  on compute.tf line 51, in resource "aws_instance" "web":
  A managed resource "aws_iam_instance_profile" "ec2_profile" has not been declared
```

### Diagnosis
Read each error literally — Terraform names the file, line, and resource:
1. The first showed `description = 99.252.7.210/32` inside `variables.tf` — an IP had been pasted into the variable's `description` field (unquoted), so Terraform tried to parse it as a number.
2. The second said a resource referenced by `compute.tf` wasn't declared. Checked the folder: `iam.tf` existed in the editor but was **unsaved** — empty on disk — so Terraform (which merges all `.tf` files) never saw it.

### Root Cause
- Error 1: right value, wrong field. The IP belongs on the command line via `-var=`, never inside a file.
- Error 2: an unsaved file (VS Code showed a white dot on the tab; the on-disk file was empty).

### Fix
- Restored `variables.tf` so `description` was a quoted string; passed the IP at runtime via `-var=`.
- Saved `iam.tf` (`Ctrl+S`), confirmed with `terraform validate` before re-planning.

### Prevention / Lessons
- **`terraform validate` before `plan`** catches empty/unsaved files and syntax errors instantly.
- Terraform is one merged config — a referenced resource must be declared *somewhere* in the folder.
- "Reference to undeclared resource" almost always means a missing, empty, or misnamed file.

---

## Scenario 6 — SSH refused: "UNPROTECTED PRIVATE KEY FILE" (Windows file permissions)

**Severity:** High (cannot access the server)
**Affected component:** Local SSH private key (`.pem`) file permissions

### Symptom
```
@@@ WARNING: UNPROTECTED PRIVATE KEY FILE! @@@
Permissions for 'portfolio-key.pem' are too open.
This private key will be ignored.
ec2-user@<IP>: Permission denied (publickey).
```
The SSH handshake itself worked (host fingerprint read and accepted) — it failed only at *loading the key*.

### Diagnosis
The error names the cause: the `.pem` was readable by other Windows users. Because the handshake
succeeded first, this was clearly a **local file permissions** problem, not network, security-group, or key-validity.

### Root Cause
The key file inherited broad read permissions from its parent folder. OpenSSH refuses a private key other users can read.

### Fix (Windows, PowerShell)
```
icacls portfolio-key.pem /inheritance:r          # remove all inherited permissions
icacls portfolio-key.pem /grant:r "tasni:R"      # grant ONLY my user, read-only
icacls portfolio-key.pem                          # verify: should show only my user (R)
```
Wrinkles along the way: `/grant:r "%USERNAME%:R"` failed with *"No mapping between account names and
security IDs"* because `%USERNAME%` is a **cmd** variable and the shell was **PowerShell**
(`$env:USERNAME`). Also over-corrected once (stripped *all* access including my own → "Permission
denied"); the target state is "readable by exactly one user," not "nobody."

### Prevention / Lessons
- Store private keys outside broadly-shared folders; lock them down immediately after creation.
- The fix is **precise**, not "lock it harder" — exactly one user, read-only.
- Know your shell: `%USERNAME%` (cmd) vs `$env:USERNAME` (PowerShell).

---

## Scenario 7 — SSH refused: "Load key: invalid format" on a valid key (PowerShell encoding)

**Severity:** High (cannot access the server)
**Affected component:** SSH private key file encoding

### Symptom
After permissions were fixed, SSH still failed — but with a *different* error:
```
Load key "portfolio-key.pem": invalid format
ec2-user@<IP>: Permission denied (publickey).
```

### Diagnosis
Viewed the file contents (`Get-Content portfolio-key.pem`) — it showed a clean
`-----BEGIN RSA PRIVATE KEY-----` … `-----END RSA PRIVATE KEY-----` block. The **content was valid**,
so "invalid format" had to be about the file's *encoding*, not its data.

### Root Cause
The key was created with PowerShell's `>` redirect, which writes files as **UTF-16 with a BOM**.
`Get-Content` displays it normally, but OpenSSH reads the raw bytes, sees the BOM/16-bit structure, and rejects it.

### Fix
Recreated the key with explicit **ASCII** encoding, then replaced the instance so it picks up the new public key:
```
del portfolio-key.pem
aws ec2 delete-key-pair --key-name portfolio-key
aws ec2 create-key-pair --key-name portfolio-key --query "KeyMaterial" --output text | Out-File -Encoding ascii portfolio-key.pem
icacls portfolio-key.pem /inheritance:r
icacls portfolio-key.pem /grant:r "tasni:R"
terraform apply -replace="aws_instance.web" -var="my_ip_cidr=<MY_IP>/32"
```
A running instance bakes in its public key at boot, so recreating the key pair in AWS doesn't update
the live box — the instance had to be replaced. (New instance = new public IP.)

### Prevention / Lessons
- On Windows/PowerShell, write key files with `Out-File -Encoding ascii`, never plain `>`.
- **Identical-looking errors can have different root causes:** "bad permissions" and "invalid format" both fail at the same step but are different problems — read the exact text.
- Minor follow-on: `ssh ... ec2-user@<IP>` with literal angle brackets → *"Could not resolve hostname <IP>"*; `< >` are placeholders, remove them.

---

## Scenario 8 — RDS creation fails: "MasterUserPassword is not a valid password"

**Severity:** Blocks deployment
**Affected component:** Terraform / RDS (`aws_db_instance`)

### Symptom
`terraform apply` ran for a while, then failed on the database:
```
Error: creating RDS DB Instance (portfolio-db): ... InvalidParameterValue:
The parameter MasterUserPassword is not a valid password.
Only printable ASCII characters besides '/', '@', '"', ' ' may be used.
```

### Diagnosis
Read the error literally: it names the parameter (`MasterUserPassword` = the DB password) and states
the exact rule — printable ASCII **except** `/`, `@`, `"`, and space. The chosen password contained
one of those forbidden characters. Not a code bug; a value that broke a service-side rule.

### Root Cause
The DB password (passed via `-var="db_password=..."`) included a reserved character.

### Fix
Re-ran `terraform apply` with a password using only allowed characters (letters, digits, and safe
symbols like `! # $ % - _`). Terraform skipped all already-created resources (state tracking) and
retried **only** the failed RDS instance — the re-apply showed `Plan: 1 to add`.

### Prevention / Lessons
- **"Valid password" ≠ "strong password."** A strong password can still violate a provider's reserved-character rule.
- Provider services each have their own input constraints; the error usually names the rule — read the second line.
- A failed apply doesn't mean starting over — Terraform tracks what already exists and retries only the failure.

---

## Scenario 9 — "Access Denied" running an AWS command from the EC2 instance (least privilege working)

**Severity:** Informational (expected behavior, not a fault)
**Affected component:** IAM instance role

### Symptom
From the EC2 instance, trying to look up the DB endpoint:
```
$ aws rds describe-db-instances ...
An error occurred (AccessDenied) ... assumed-role/portfolio-ec2-role ... is not authorized to
perform: rds:DescribeDBInstances ... because no identity-based policy allows the action
```

### Diagnosis
The error names the principal (`assumed-role/portfolio-ec2-role`) and the denied action
(`rds:DescribeDBInstances`). The instance role grants only **S3 read + CloudWatch** (defined in
`iam.tf`) — it was never given RDS permissions. The same command run from the **laptop** (as
`Project-Admin`, an admin) worked fine — same command, different identity, different result.

### Root Cause
Not a misconfiguration — the role correctly lacks RDS permissions, so AWS denied the call. This is
least privilege functioning as designed.

### Fix / Response
No fix needed. Retrieved the DB endpoint from the **laptop** instead (where the identity has rights):
```
aws rds describe-db-instances --db-instance-identifier portfolio-db --query "DBInstances[].Endpoint.Address" --output text
```

### Prevention / Lessons
- A denial isn't always a bug — sometimes it's proof the security boundary is holding.
- **Who am I acting as?** The instance runs as its role (limited); the laptop runs as the admin user. Run privileged lookups from the identity that has the rights.
- This is a strong interview point: the web server couldn't even read RDS metadata, exactly as intended.

---

## Scenario 10 — "Unknown MySQL server host" when connecting to RDS

**Severity:** Medium (blocks DB connection)
**Affected component:** DB endpoint / DNS resolution

### Symptom
Connecting from the web tier:
```
$ mysql -h portfolio-db.abc123xyz.us-east-1.rds.amazonaws.com -u admin -p
ERROR 2005 (HY000): Unknown MySQL server host 'portfolio-db.abc123xyz...' (-2)
```

### Diagnosis
"Unknown host" = the name couldn't be resolved to an address, i.e. that hostname doesn't exist. The
hostname used was a **placeholder** (`abc123xyz`), not the real endpoint. (Contrast with a timeout,
which would point to a security group / routing problem — this was a name-resolution failure, a
different class entirely.)

### Root Cause
Connected with an example/placeholder endpoint instead of the real one.

### Fix
Retrieved the real endpoint from the laptop (`aws rds describe-db-instances ... Endpoint.Address`),
then connected with it. Result: a `MySQL [(none)]>` prompt, and `SHOW DATABASES;` listed
`portfolioapp` — confirming the full web→DB path across the private network.

### Prevention / Lessons
- Anything that looks like a sample value (`abc123xyz`, `<brackets>`) must be replaced with the real value.
- **"Unknown host" (DNS) vs. "timed out" (firewall/SG)** are different root causes — the error text tells you which layer failed.
- The successful connection also *proved the security design*: the DB accepted the connection only because it came from the web tier's security group.

---

## Scenario 11 — CloudWatch alarm fired: high CPU (incident response)

**Severity:** Varies (here: a controlled drill)
**Affected component:** Monitoring / EC2 utilization

### Symptom
The `portfolio-web-high-cpu` CloudWatch alarm transitioned from `OK` to `ALARM`, and an SNS
notification email arrived: the web server's CPU had stayed above the 70% threshold.

### Diagnosis
1. Checked the alarm/metric — CPU was pinned near 100%.
   ```
   aws cloudwatch describe-alarms --alarm-names portfolio-web-high-cpu --query "MetricAlarms[].StateValue" --output text
   ```
2. SSH'd into the instance and ran `top` to see *what* was consuming the CPU — found runaway
   processes saturating both vCPUs. The alarm told me *that* something was wrong; `top` told me *what*.

### Root Cause
In this drill, deliberately-launched busy loops (`while true` background jobs) pegged the CPU to
exercise the alarm end to end. *In a real incident, this step is where you'd identify the actual
offending process or application.*

### Fix / Response
Killed the offending processes (`kill %1 %2` / `pkill -f "while true"`); CPU dropped; within a couple
of minutes the alarm returned to `OK` and sent a recovery notification.

### Prevention / Lessons
- **An alarm is the start of an investigation, not the diagnosis** — it reports a *symptom* (high
  CPU); you SSH in and find the *cause*.
- Thresholds must match real baseline behavior, or alarms become noise.
- **SNS decouples detection from delivery:** the alarm publishes to a topic, the topic fans out to
  subscribers (email). The same alarm could notify several channels without changing the alarm.
- Verified the full incident lifecycle: detect → alert → investigate → remediate → recover.

---

# Planned scenarios (remaining optional breaks)

## Scenario 12 — "Access Denied" when the app calls S3  *(deliberate break / fix)*

**Severity:** Medium (app feature broken)
**Affected component:** IAM instance role / S3

### Symptom
On the EC2 instance, the S3 command that worked previously now fails:
```
$ aws s3 ls
An error occurred (AccessDenied) when calling the ListBuckets operation:
User: arn:aws:sts::281414431415:assumed-role/portfolio-ec2-role/i-08cec44c1e402f412
is not authorized to perform: s3:ListAllMyBuckets because no identity-based policy
allows the s3:ListAllMyBuckets action
```

### Diagnosis
Used the two-question IAM playbook: *who is acting, and what are they allowed to do?*
1. **Who?** The error names the principal: `assumed-role/portfolio-ec2-role` — the instance acting
   as its IAM role (not a user, not stored keys).
2. **What's it allowed to do?** Checked from the laptop (as the admin user):
   ```
   aws iam list-attached-role-policies --role-name portfolio-ec2-role --query "AttachedPolicies[].PolicyName" --output text
   ```
   Returned only `CloudWatchAgentServerPolicy` — **no S3 policy attached.**
3. Symptom (denied on the box) matched cause (no S3 policy on the role).

### Root Cause
The `AmazonS3ReadOnlyAccess` policy attachment had been removed from the role (the `s3_read`
block in `iam.tf` was commented out). IAM is **deny-by-default**: with no policy granting the
action, S3 is denied.

### Fix
Re-enabled the attachment in `iam.tf` and applied:
```hcl
resource "aws_iam_role_policy_attachment" "s3_read" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess"
}
```
```
terraform apply ...   # Plan: 1 to add
```
Verified from **both sides**: `list-attached-role-policies` (laptop) showed both policies again, and
`aws s3 ls` (on the instance) succeeded with no error.

### Prevention / Lessons
- **The error names the exact missing action** (`s3:ListAllMyBuckets`) — read it.
- Deny-by-default means least privilege must still include *every* action the app genuinely needs.
- **Test from the right identity:** `aws s3 ls` on the *laptop* (admin) always works and proves
  nothing; the *instance* (limited role) is the patient. Same command, different identity, different result.
- Role credentials are cached briefly on the instance — a permission change can take ~30–60s to take effect.

## Scenario 13 — `terraform apply` fails: "DBInstanceAlreadyExists" (state drift)  *(real)*

**Severity:** Blocks deployment
**Affected component:** Terraform state vs. live AWS (RDS)

### Symptom
A routine `terraform apply` failed while creating the database:
```
Error: creating RDS DB Instance (portfolio-db): ... DBInstanceAlreadyExists:
DB instance already exists
  with aws_db_instance.main, on database.tf line 34
```

### Diagnosis
Terraform was trying to *create* `portfolio-db`, but AWS said it already exists — so Terraform's
**state** and the **live account** disagreed. Confirmed the DB really existed:
```
aws rds describe-db-instances --db-instance-identifier portfolio-db --query "DBInstances[].DBInstanceStatus" --output text
# -> available
```
So the database was live in AWS but absent from Terraform state — Terraform therefore thought it
needed to build a new one and collided with the real one. Likely cause: a previous `terraform
destroy` that didn't fully complete (RDS deletes take minutes), leaving the DB running while state
no longer tracked it. This is **state drift**.

### Root Cause
The RDS instance existed in AWS but not in Terraform's state file. Terraform trusts its state as the
source of truth, not a live scan of the account — so the divergence caused a create-collision.

### Fix
Reconciled the drift by adopting the existing resource into state instead of recreating it:
```
terraform import aws_db_instance.main portfolio-db
# Import successful!
```
The next `terraform apply` then showed `0 added, 1 changed, 0 destroyed` — no collision, DB intact.

### Prevention / Lessons
- **Terraform trusts its state file, not reality** — when they diverge you get collisions.
- `terraform import` adopts an existing real resource into state (the right move when you want to keep it);
  alternatively, delete the orphan and re-apply (fine for throwaway resources).
- **Always confirm a `destroy` actually finished** (`Destroy complete!` + an `aws ... describe` check
  returning `NotFound`). An interrupted destroy is exactly what caused this.

## Scenario 14 — App can't reach the database
**Affected component:** RDS / DB security group
*(Deliberately break the DB SG so it no longer references the web SG. Symptom: connection timeout
(not "unknown host"). Confirm RDS `available`; check DB SG inbound; restore the `security_groups` reference in `database.tf`.)*

## Scenario 15 — Website returns a 5xx error
**Affected component:** Application / web server health
*(Stop the web service or break a dependency. Diagnose: SSH in, check the service, read logs, separate "reachable" from "working.")*

---

*Real lived entries: Scenarios 2–13 (twelve), including a deliberate S3 break and a state-drift
import. Scenario 1 is an illustrative template; Scenarios 14–15 are optional remaining breaks.*
