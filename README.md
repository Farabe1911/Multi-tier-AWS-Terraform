# Multi-Tier Web App on AWS with Terraform — Deploy, Monitor & Troubleshoot

A complete multi-tier web application on AWS, provisioned **entirely with Terraform**, with
monitoring and alerting and a real-world **troubleshooting runbook** documenting how production-style
issues were diagnosed and fixed.

Built to demonstrate the core skills of a cloud support / cloud operations role: standing up real
infrastructure, configuring it securely, monitoring it, and — most importantly — **diagnosing and
resolving issues** the way a support engineer does.

> **Tech:** AWS · Terraform · EC2 · RDS (MySQL) · S3 · VPC · IAM · CloudWatch · SNS · Linux · Bash
> **Cost:** Runs within AWS free-tier / credit limits, with a billing budget and a CloudWatch
> billing alarm configured *before* any resource was deployed; the whole stack tears down with one command.

---

## Contents
- [Overview](#overview)
- [Architecture](#architecture)
- [AWS Services Used](#aws-services-used)
- [Repository Structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [Deploy](#deploy)
- [Verify It Works](#verify-it-works)
- [Troubleshooting Runbook](#troubleshooting-runbook)
- [Clean Up](#clean-up-avoid-surprise-costs)
- [What I Learned](#what-i-learned)
- [Skills Demonstrated](#skills-demonstrated)

---

## Overview

This project provisions a small but realistic two-tier web application and the network, security,
and monitoring around it. The web application itself is intentionally minimal — the focus is the
**infrastructure, the automation, and the operational documentation**, not application code.

The whole environment is defined as code with Terraform, so it can be deployed and destroyed with a
single command and reproduced identically every time. After building it, I deliberately introduced
realistic failures (a removed IAM permission, state drift, and others), diagnosed each from symptom
to root cause, and documented the resolution in a support-style runbook.

---

## Architecture

![Architecture diagram](architecture.svg)

**Request flow:** Users reach the **EC2 web server** in a public subnet through an **Internet
Gateway**. The web server connects to a **MySQL RDS database** in a private subnet, which only
accepts connections from the web tier's security group. The web server can also reach **S3** and
**CloudWatch** using permissions granted by a least-privilege **IAM role** — no long-lived
credentials live on the instance. **CloudWatch + SNS** provide metrics, an alarm, and email alerting.

Key design choices:
- **Public/private subnet split** — the database has *no route to the internet*; only the web tier can reach it. (A subnet is "private" precisely because its route table has no path to the internet gateway.)
- **No NAT gateway** — a deliberate cost choice; the managed RDS database needs no outbound internet access, and a NAT gateway bills hourly.
- **Least-privilege IAM** — the EC2 instance assumes an instance role granting only S3 + CloudWatch; verified that the instance is *unable* to perform actions it wasn't granted.
- **Security groups as tier-to-tier firewalls** — the database security group trusts the *web security group* as its source, not an IP range.
- **No secrets in code** — the database password is supplied as a runtime variable; nothing sensitive is committed to version control.
- **Everything as code** — no console clicking; the environment is reproducible and version-controlled.

---

## AWS Services Used

| Service | Role in this project |
|---|---|
| **VPC** | Isolated network: public subnet + two private subnets (two AZs), route tables, internet gateway |
| **EC2** | Web tier — hosts the application (Amazon Linux 2023) |
| **RDS (MySQL)** | Data tier — managed relational database in the private subnets |
| **S3** | Object storage for application assets (public access fully blocked) |
| **IAM** | Least-privilege instance role granting EC2 access to S3 + CloudWatch, via an instance profile |
| **CloudWatch** | Metrics + a CPU-utilization alarm |
| **SNS** | Delivers alarm notifications to email |
| **Terraform** | Infrastructure-as-code provisioning the entire stack |

---

## Repository Structure

```
.
├── README.md                  # You are here
├── architecture.svg           # Architecture diagram
├── RUNBOOK.md                 # Troubleshooting runbook (real break/fix scenarios)
├── PROJECT_PLAN.md            # Phase-by-phase build log
└── terraform/
    ├── main.tf                # Provider + version pinning, region
    ├── network.tf             # VPC, subnets (1 public, 2 private), IGW, route table
    ├── compute.tf             # EC2 instance + web security group + AMI lookup + user-data
    ├── iam.tf                 # IAM role, policy attachments, instance profile
    ├── storage.tf             # S3 bucket + public-access block
    ├── database.tf            # RDS instance, DB subnet group, DB security group
    ├── monitoring.tf          # SNS topic + subscription + CloudWatch CPU alarm
    ├── variables.tf           # Input variables (my_ip_cidr, db_password, alert_email, key_name)
    └── outputs.tf             # Web server public IP / URL
```

> **Never committed:** Terraform state (`*.tfstate*`), the `.terraform/` provider cache, any
> `*.tfvars`, and the SSH private key (`*.pem`) — all excluded via `.gitignore`. State files can
> contain secrets in plaintext, so keeping them out of version control is essential.

---

## Prerequisites

- An AWS account (the free-tier model changed in 2025 — new accounts get credits + a 6-month free plan; a billing budget and alarm are set up first)
- [Terraform](https://developer.hashicorp.com/terraform/install) installed
- [AWS CLI](https://aws.amazon.com/cli/) installed and configured (`aws configure`) as a non-root IAM user
- An EC2 SSH key pair (referenced by `key_name`)

---

## Deploy

The configuration takes three runtime variables so no secrets or personal values are stored in code:
`my_ip_cidr` (your IP, to scope SSH), `db_password`, and `alert_email`.

```bash
cd terraform

# 1. Initialize (downloads the AWS provider)
terraform init

# 2. Validate the configuration
terraform validate

# 3. Preview exactly what will be created
terraform plan \
  -var="my_ip_cidr=YOUR.IP.ADDRESS/32" \
  -var="db_password=YOUR_DB_PASSWORD" \
  -var="alert_email=you@example.com"

# 4. Create the infrastructure
terraform apply \
  -var="my_ip_cidr=YOUR.IP.ADDRESS/32" \
  -var="db_password=YOUR_DB_PASSWORD" \
  -var="alert_email=you@example.com"
```

After `apply`, Terraform prints the web server's public IP/URL. Confirm the SNS subscription via the
email AWS sends, or the alarm can't notify you.

> Tip: get your current IP from `https://checkip.amazonaws.com` and append `/32`. The RDS password
> must use only printable ASCII excluding `/`, `@`, `"`, and space.

---

## Verify It Works

- [ ] Open the web server's public URL — the page loads.
- [ ] `ssh` into the instance with your key (SSH is allowed only from your IP).
- [ ] On the instance, `aws sts get-caller-identity` shows an **assumed-role** ARN (no stored keys).
- [ ] From the instance, connect to MySQL and run `SHOW DATABASES;` — the app database appears.
- [ ] `aws rds describe-db-instances ... PubliclyAccessible` returns `false`.
- [ ] CloudWatch shows the alarm in `OK`; triggering high CPU transitions it to `ALARM` and emails you.

---

## Troubleshooting Runbook

The core of this project. See **[RUNBOOK.md](RUNBOOK.md)** for full diagnostic walkthroughs — each
documents the symptom, the diagnostic steps, the root cause, and the fix, written the way a support
engineer documents a resolved ticket. Twelve real, lived scenarios, including:

| Scenario | Root-cause category |
|---|---|
| SSH refused — "unprotected private key file" | Local file permissions (Windows ACLs) |
| SSH refused — "invalid format" on a valid key | File encoding (PowerShell UTF-16 vs ASCII) |
| "Access Denied" calling S3 from the instance | IAM least-privilege / missing policy |
| `DBInstanceAlreadyExists` on apply | Terraform **state drift** → reconciled with `terraform import` |
| RDS create fails — invalid password | Service-specific input constraints |
| Billing console "access denied" despite admin | Account-level IAM-billing toggle |
| CloudWatch alarm fired | Monitoring / incident response (full lifecycle) |

---

## Clean Up (avoid surprise costs)

A billing **budget** and a **CloudWatch billing alarm** were configured *before* any deployment.
Resources are destroyed when not in use:

```bash
cd terraform
terraform destroy \
  -var="my_ip_cidr=YOUR.IP.ADDRESS/32" \
  -var="db_password=YOUR_DB_PASSWORD" \
  -var="alert_email=you@example.com"
```

Always confirm it finishes (`Destroy complete!`) — RDS takes a few minutes to delete. Verify with
`aws rds describe-db-instances --db-instance-identifier portfolio-db` returning `DBInstanceNotFound`.

---

## What I Learned

*(Draft — rewrite in your own voice.)*

- **AWS networking is about routing, not labels.** A subnet is "public" or "private" entirely
  because of whether its route table has a path to the internet gateway — that one idea makes the
  whole VPC design click, and it's why the database is safe in a private subnet.
- **Least privilege is something you can prove, not just claim.** The EC2 instance reaches AWS by
  assuming an IAM role with only the permissions it needs — and when I removed its S3 policy, it was
  correctly denied. No long-lived keys ever live on the box.
- **Infrastructure as code makes destruction safe.** Because the whole environment rebuilds from one
  command, I can tear it down between sessions to avoid cost and recreate it identically — something
  you can't safely do by clicking through a console.
- **Terraform trusts its state, not reality.** When a leftover database existed in AWS but not in
  state, `apply` collided; I reconciled the drift with `terraform import` rather than rebuilding.
- **Reading the error *is* the diagnosis.** "Timeout vs. connection refused," "invalid format vs.
  bad permissions," "access denied because no policy allows the action" — the exact wording almost
  always names the layer that failed and points at the fix.
- **Monitoring is only real once you've seen it fire.** Building a CloudWatch alarm is easy; watching
  it detect a CPU spike, page me by email, and recover after I killed the process is what made
  incident response concrete.

---

## Skills Demonstrated

- **Cloud infrastructure:** Deployed and configured a secure, multi-tier AWS environment (VPC, EC2, RDS, S3).
- **Infrastructure as Code:** Provisioned the entire stack reproducibly with Terraform; handled state drift with `terraform import`.
- **Troubleshooting:** Diagnosed and resolved 12 real failure scenarios from symptom to root cause, documented in a support-style runbook.
- **Security:** Least-privilege IAM with instance roles (no stored keys), network segmentation, secrets kept out of version control.
- **Monitoring & incident response:** CloudWatch metrics + alarm wired to SNS email; exercised the full detect → alert → remediate → recover lifecycle.
- **Cost management:** Worked within free-tier/credit limits with a budget and billing alarm; routine teardown to avoid idle spend.

---

**Author:** [Your Name] · [LinkedIn] · [GitHub] · [Email]
