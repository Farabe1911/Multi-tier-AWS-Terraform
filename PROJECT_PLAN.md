# Project Plan & Syllabus — Multi-Tier Web App on AWS with Terraform

A step-by-step roadmap for building the cloud portfolio project, designed so you can
**stop at the end of any step and resume cleanly later**. Check boxes off as you go.

> **Target role:** Cloud Support / Technical Support Engineer → CloudOps / Junior Cloud Engineer
> **Three things this project proves:** (1) I can deploy & configure real cloud infra,
> (2) I can diagnose & fix issues and document them, (3) I can automate it as code.

---

## ⏯️ Where we left off (update this each session)

- **Current phase:** Phase 6 — Polish (README, resume bullets, "talk through this project", GitHub)
- **Status:** Phases 0–5 effectively done. Full three-tier stack built, verified, monitored, and a
  **deliberate S3 Access-Denied break diagnosed and fixed**. Also reconciled real **state drift**
  with `terraform import` after a `DBInstanceAlreadyExists` error. Environment torn down and
  confirmed at $0 (`DBInstanceNotFound`). Runbook now has **12 real, lived scenarios** (target was 6–8).
- **NEXT ACTION next session:** Phase 6 — write/finish the README, draft 3–4 resume bullets and a
  "talk through this project" interview answer, sanity-check `.gitignore` (no secrets/state/.pem),
  `git init` and push to GitHub. No infrastructure risk — this is the writing/polish lift.
- **Optional later:** two remaining deliberate breaks if wanted (broken DB security group → timeout;
  stop the web service → 5xx). Not required — the runbook is already well past target.
- **⚠️ Rebuild reminder:** `terraform apply` with 3 `-var` flags (IP, db_password, alert_email);
  re-check `checkip.amazonaws.com` first; re-confirm the SNS email after a rebuild.

---

## 🧭 The phases at a glance

| Phase | What | Costs money? | Status |
|---|---|---|---|
| 0 | Foundation & cost safety (account, security, tools, budget) | No | ✅ Done |
| 1 | The network — VPC, subnets, gateway, routes (Terraform basics) | No (free) | ✅ Done |
| 2 | Compute — EC2 web server + IAM role | Yes (small) | ✅ Done |
| 3 | Storage & data — S3 bucket + RDS database | Yes (small) | ✅ Done |
| 4 | Monitoring — CloudWatch metrics + a real alarm | Negligible | ✅ Done |
| 5 | **Break / fix — the troubleshooting runbook (the centerpiece)** | No new resources | ✅ Done* |
| 6 | Polish — README, diagram, resume bullets, interview answer | No | ◻ Next |
| 7 | *(Stretch)* ops script + dashboard | Negligible | ◻ |

> **Golden rule:** after working with billable resources (Phases 2–4), if you're done for the
> session run `terraform destroy` to stop all spend, then `terraform apply` to rebuild next time.
> The whole point of infrastructure-as-code is that rebuilding is one command.

---

## Phase 0 — Foundation & cost safety  ✅ DONE

**Goal:** a secured AWS account, tools installed, and spend guardrails — *before* any billable resource exists.

- [x] Create AWS account on the **Free Plan** (overage-protected; card not charged)
- [x] Enable **MFA on the root user**; stop using root for daily work
- [x] Create IAM user **`Project-Admin`** with **AdministratorAccess**
- [x] Enable **MFA on `Project-Admin`**
- [x] Create an **access key** for the CLI *(rotated after a leak — good incident practice)*
- [x] Install **AWS CLI** (2.35.x) and **Terraform** (1.15.x)
- [x] Install **VS Code** + the **HashiCorp Terraform** extension
- [x] `aws configure` → region **`us-east-1`**, output **`json`**; verified with `aws sts get-caller-identity`
- [x] **Budget** created (AWS Budgets, email alert)
- [x] **CloudWatch billing alarm** created (`EstimatedCharges`, us-east-1, SNS email confirmed)
- [x] Confirmed root has **no access key** (root used for emergencies only)

---

## Phase 1 — The network (VPC)  ✅ DONE  *(free)*

**Goal:** learn the Terraform loop (`init → plan → apply`) and build the private network everything lives in.

- [x] Create project folder `aws-portfolio/` + `terraform/`; open in VS Code
- [x] Write **`main.tf`** — provider + version pin, region
- [x] Write **`network.tf`** — VPC, internet gateway, public subnet, **two** private subnets
      (added `private_b` in a 2nd AZ for the RDS subnet-group requirement), public route table + association
- [x] Write **`.gitignore`** — exclude `*.tfstate`, `.terraform/`, `*.tfvars`, `*.pem`
- [x] `terraform init` → initialized
- [x] `terraform plan` / `terraform apply` → 6 resources added
- [x] Verify: `aws ec2 describe-vpcs ...` → returned `vpc-0f6466d3db5d69c3e`

**Interview points locked in:** the DB goes in a *private* subnet because its route table has **no
route to the internet gateway** — that's what "private" means mechanically; the IGW is a two-way
door, NAT would be a one-way outbound door (we built the IGW, skipped NAT to save money);
Terraform infers build order from references.

---

## Phase 2 — Compute (EC2) + IAM  ✅ DONE  *(small billable)*

**Goal:** stand up the web server and give it permissions the *right* way (a role, not hardcoded keys).

- [x] Create an **SSH key pair** (`portfolio-key`) *(recreated once to fix a file-encoding issue)*
- [x] Write **`compute.tf`** — EC2 in the public subnet + **web security group**
      (SSH **scoped to my IP**, HTTP from anywhere)
- [x] **user-data** script serves a simple web page on boot
- [x] Write **`iam.tf`** — IAM role + instance profile, least-privilege (**S3 read + CloudWatch**), no keys on the box
- [x] `terraform apply`
- [x] Verify: web page loads in browser; `ssh` works; on the box, `aws sts get-caller-identity`
      shows an **`assumed-role`** ARN (role, not stored keys)
- [x] `terraform destroy` at end of session → back to $0

**Interview points:** instance roles vs. long-lived keys; least privilege; security groups as a
stateful firewall; SSH scoped to my IP, not `0.0.0.0/0`.

---

## Phase 3 — Storage (S3) + Database (RDS)  ✅ DONE  *(small billable)*

**Goal:** add the object store and the managed database in the private subnet. *(Drafted by me in
"you write it" mode — found resources in the docs, fixed duplicate labels, swapped placeholder
names, reasoned through the web-vs-db security reference.)*

- [x] Write **`storage.tf`** — S3 bucket + `aws_s3_bucket_public_access_block` (all 4 flags true)
- [x] Write **`database.tf`** — `aws_db_subnet_group` (2 private subnets), `aws_security_group` "db"
      (ingress 3306 **from the web SG**, not an IP), `aws_db_instance` (MySQL, `db.t3.micro`)
- [x] DB password kept **out of code** — `var.db_password` (`sensitive = true`), passed at runtime
- [x] `publicly_accessible = false` on the DB
- [x] `terraform apply` (rebuilt Phases 1–2 + added Phase 3)
- [x] Verify: DB status `available`; `PubliclyAccessible = false`; connected from the web tier with
      `mysql` and ran `SHOW DATABASES;` → saw `portfolioapp`
- [ ] `terraform destroy` at end of session ← **confirm this was run**

**Interview points:** RDS (managed: backups/patching) over self-hosting; tier-to-tier access by
**referencing security groups**, not IPs; the DB has no public route; the instance role couldn't
even query RDS metadata (`rds:DescribeDBInstances` denied) — least privilege proven.

---

## Phase 4 — Monitoring (CloudWatch)  ✅ DONE  *(negligible cost)*

**Goal:** prove you can watch the workload and get alerted.

- [x] Write **`monitoring.tf`** — `aws_sns_topic`, `aws_sns_topic_subscription` (email),
      `aws_cloudwatch_metric_alarm` on **CPUUtilization > 70% for 2 min** *(drafted by me)*
- [x] Add `alert_email` variable; passed at runtime
- [x] Wire the alarm to the **SNS topic → email**; **confirmed** the subscription (real ARN)
- [x] `terraform apply`; alarm appeared and reached `OK`
- [x] **Triggered it for real:** SSH'd in, pegged CPU with busy loops, alarm went `OK → ALARM`,
      received the SNS email, killed the processes, alarm recovered to `OK` (full incident lifecycle)
- [x] Captured as **runbook Scenario — CloudWatch alarm fired**

**Interview points:** an alarm is the *start* of an investigation, not the diagnosis; thresholds
must be tuned to real baseline behavior or they just create noise; SNS decouples the alarm from the
delivery channel (alarm → topic → subscribers).

---

## Phase 5 — Break / fix: the troubleshooting runbook  *(THE CENTERPIECE)*

**Goal:** deliberately break the environment, diagnose symptom → root cause, fix in code, document
like a resolved ticket. Aim for 6–8 strong entries. **Already well past that with real ones.**

**Documented in RUNBOOK.md (real, lived):**
- [x] CLI authenticating with wrong values after `aws configure` (wrong field / duplicated key)
- [x] Exposed credentials → rotation as incident response
- [x] "You need permissions" on Billing despite AdministratorAccess (account-level toggle)
- [x] `terraform plan` fails — "Invalid number literal" + "Reference to undeclared resource" (unsaved file)
- [x] SSH refused — "UNPROTECTED PRIVATE KEY FILE" (Windows file permissions)
- [x] SSH refused — "Load key: invalid format" (PowerShell UTF-16 encoding)
- [x] RDS create fails — `InvalidParameterValue` (forbidden password characters)
- [x] `AccessDenied` from the instance (`rds:DescribeDBInstances`) — least privilege working
- [x] "Unknown MySQL server host" (placeholder vs. real endpoint)
- [x] **CloudWatch alarm fired** — full incident lifecycle (triggered, alerted, killed process, recovered)
- [x] **Deliberate S3 "Access Denied"** break — diagnosed (role lost its S3 policy), fixed, verified from both sides
- [x] **State drift** — `DBInstanceAlreadyExists`; reconciled the live DB into state with `terraform import`

**Optional remaining breaks (not required — runbook already at 12):**
- [ ] App can't reach the database (break the DB security group reference → timeout)
- [ ] Website returns 5xx (stop the web service / break a dependency)

---

## Phase 6 — Polish the repo  *(no cost)*

- [ ] Organize the repo: `README.md`, `architecture.svg`, `RUNBOOK.md`, `PROJECT_PLAN.md`, `terraform/`, `scripts/`
- [ ] Finish the **README** (overview, architecture, deploy/destroy, "What I Learned")
- [ ] Confirm `.gitignore` protects state + tfvars + pem; double-check **no secrets** committed
- [ ] Confirm the architecture diagram matches what was built
- [ ] Write **3–4 resume bullet points**
- [ ] Write a short **"talk through this project"** interview answer
- [ ] Push to **GitHub**; sanity-check the rendered repo

---

## Phase 7 — Stretch (only after the core is clean)

- [ ] A small **shell/Python ops script** (e.g. `health_check.sh`)
- [ ] An extra **CloudWatch alarm or a simple dashboard**

---

## 🧰 Command cheat-sheet

```bash
# Identity / sanity
aws sts get-caller-identity
aws configure list
aws iam list-attached-user-policies --user-name Project-Admin

# Find the DB endpoint (run from LAPTOP — the instance role can't query RDS)
aws rds describe-db-instances --db-instance-identifier portfolio-db --query "DBInstances[].Endpoint.Address" --output text

# Terraform loop (inside terraform/) — note BOTH -var flags now
terraform init
terraform validate
terraform plan  -var="my_ip_cidr=YOUR.IP/32" -var="db_password=YOURPASS"
terraform apply -var="my_ip_cidr=YOUR.IP/32" -var="db_password=YOURPASS"
terraform destroy -var="my_ip_cidr=YOUR.IP/32" -var="db_password=YOURPASS"
```

## 💸 Cost-safety rules (non-negotiable)
- Free Plan = card not charged; worst case the account pauses. Still stay disciplined.
- **One region only** (`us-east-1`).
- **No NAT Gateway** — bills hourly, not needed.
- `terraform destroy` when done for the session (RDS is the priciest piece).
- Re-check `checkip.amazonaws.com` before rebuilding — home IP drifts; a stale `my_ip_cidr` = SSH timeout.

## 🔐 Security rules (non-negotiable)
- Never commit `*.tfstate`, `*.tfvars`, `*.pem`, or any secret to Git.
- Never paste a secret (access key, DB password, private key) into chat/tickets/screenshots → rotate if leaked.
- Least privilege everywhere: EC2 role gets only S3 + CloudWatch; SSH scoped to my IP; DB reachable only from the web SG.
- Root: MFA on, no access key, used only for emergencies.

---

## How each phase maps to the cloud support role (for interviews)
- **Phases 1–4 (deploy/configure):** "I can stand up and wire real infrastructure, not just read about it."
- **Phase 5 (break/fix runbook):** "I diagnose from symptom to root cause and document the resolution" — the heart of support.
- **All phases as Terraform:** "I can automate and reproduce environments as code."
