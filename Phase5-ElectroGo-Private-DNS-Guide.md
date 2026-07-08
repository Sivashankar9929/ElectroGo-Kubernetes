# Phase 5 — Kubernetes Orchestration (AKS)
## ElectroGo Platform — Complete Spoon-Fed Runbook (Kubernetes-Only, Private-DNS, Portal + PowerShell Edition)
### Every step, start to finish — no Azure CLI, no public IPs, everything via Portal + PowerShell + Private DNS

**Goal:** Run ElectroGo at scale on AKS with self-healing, autoscaling, and declarative
configuration — provisioned entirely through Terraform, verified and operated through the
**Azure Portal** and **PowerShell** (the Az PowerShell module, kubectl, Helm, Docker) — with no
`az` CLI commands anywhere in this guide — and every user-facing endpoint kept
**internal-only**, tied together by a Private DNS Zone instead of public IP addresses.

## Why this edition exists

Two constraints shaped this version:

1. **No Azure CLI (`az`).** Every place an `az` command would normally be used, this guide
   instead uses either a Portal click-path, or the **Az PowerShell module** (a genuinely
   different tool from the CLI — `Connect-AzAccount`, `Import-AzAksCredential`, etc.).
2. **No public IPs.** This subscription/environment restricts public IP creation. Every
   AKS-facing endpoint is internal-only with a fixed private IP, tied together by a Private DNS
   Zone (`electrogo.internal`). There's also no standalone VM/Load Balancer in this version —
   Kubernetes-only, matching the Phase 5 (AKS) spec exactly.

| Component | Setup |
|---|---|
| AKS `LoadBalancer` Service | Internal, fixed private IP `10.0.16.250` |
| Ingress | NGINX (not AGIC), internal, fixed private IP `10.0.16.251` |
| DNS | Private DNS Zone `electrogo.internal`, linked to the VNet |

Friendly names used throughout instead of raw IPs:
- `http://aks-app.electrogo.internal` — direct AKS LoadBalancer Service
- `http://electrogo.internal` — via NGINX Ingress (the "production" path)

**Important constraint:** because everything is internal, these names only resolve/connect
from **inside the VNet** — a pod in the cluster, a peered network, or a VPN connection. Section
13.4 shows how to test this with a temporary debug pod, which needs nothing extra provisioned.

---

## Table of Contents

1. Prerequisites and one-time setup (Portal + PowerShell)
2. Understanding the project layout
3. Filling in your real configuration values
4. Provisioning everything with Terraform
5. Verifying the resource group, network, and Private DNS zone (Portal)
6. Verifying the MySQL database (Portal)
7. Connecting to the AKS cluster with PowerShell and verifying it
8. Verifying ACR is attached via Managed Identity (Portal)
9. Building and pushing the application image (Portal + PowerShell + Docker)
10. Namespaces
11. ConfigMaps
12. Secrets via Key Vault and the CSI driver (Portal + kubectl)
13. Deployment, internal Services, and verifying the app is running
14. Ingress — internal NGINX Ingress Controller
15. Horizontal Pod Autoscaler
16. CI/CD pipeline (Azure DevOps Portal)
17. Full documentation and screenshot package
18. Troubleshooting index

---

## 1. Prerequisites and one-time setup (Portal + PowerShell)

### 1.1 Software you need installed locally

| Tool | Check with | Notes |
|---|---|---|
| Terraform ≥ 1.6 | `terraform -version` | |
| **Az PowerShell module** | `Get-Module -ListAvailable Az` | This replaces the Azure CLI entirely in this guide |
| kubectl | `kubectl version --client` | Not Azure-specific — the standard Kubernetes tool |
| Helm | `helm version` | |
| Docker Desktop | `docker version` | |
| Git | `git --version` | |

**Install the Az PowerShell module** (one-time, if `Get-Module -ListAvailable Az` returns
nothing):
```powershell
Install-Module -Name Az -Scope CurrentUser -Repository PSGallery -Force
```

### 1.2 Sign in with PowerShell (replaces `az login`)

```powershell
Connect-AzAccount
```

This opens a browser window for interactive sign-in. Once signed in, confirm the right
subscription is active:
```powershell
Get-AzContext
```

If it shows the wrong subscription (e.g., you have more than one):
```powershell
Set-AzContext -SubscriptionId "<your-subscription-id>"
```

> Screenshot 00: Portal → your subscription's **Overview** blade, to visually confirm the
> Subscription ID matches what `Get-AzContext` printed → `00-subscription-overview.png`.

### 1.3 Rotate every credential that has previously been shared or exposed

If an Azure AD app secret or a database password was ever pasted into a chat, committed to a
file, or shared outside a secrets manager, rotate it now — entirely through the Portal:

1. Portal → **Microsoft Entra ID** → **App registrations** → your app → **Certificates &
   secrets** → delete the old secret → **+ New client secret** → copy the new value
   immediately (shown only once).
2. Set a brand-new MySQL admin password directly in `terraform.tfvars` in Section 3.

### 1.4 Set your Azure credentials as environment variables for Terraform

Terraform's `azurerm` provider reads these automatically — find every value in the Portal, not
via CLI:

- **Subscription ID:** Portal → **Subscriptions** → your subscription → copy **Subscription
  ID**.
- **Tenant ID:** Portal → **Microsoft Entra ID** → **Overview** → copy **Tenant ID**.
- **Client ID / Secret:** from the App Registration in step 1.3.

```powershell
$env:ARM_CLIENT_ID       = "<service-principal-app-id>"
$env:ARM_CLIENT_SECRET   = "<the-new-secret-from-step-1.3>"
$env:ARM_TENANT_ID       = "<your-tenant-id>"
$env:ARM_SUBSCRIPTION_ID = "<your-subscription-id>"
```

### 1.5 Set the Terraform remote-state storage key

Portal → **Storage accounts** → your state storage account → **Access keys** → **Show** next
to key1 → copy it.

```powershell
$env:ARM_ACCESS_KEY = "<paste-key1-here>"
```

> Screenshot 01: the state storage account's **Containers** blade showing `tfstate` →
> `01-tfstate-container.png`.

---

## 2. Understanding the project layout

```
electrogo-platform/
├── infra/
│   ├── versions.tf, variables.tf, terraform.tfvars(.example)
│   ├── main.tf                  resource group + module calls + Private DNS A records
│   ├── aks.tf, acr-attach.tf, agic.tf (inert), keyvault.tf, outputs.tf
│   └── modules/
│       ├── network/    VNet + 4 subnets + Private DNS Zone + AKS identity/RBAC
│       └── database/   private MySQL Flexible Server
├── k8s/
│   ├── base/            plain kubectl-apply manifests (internal LB, NGINX ingress)
│   └── helm/electrogo-chart/  same, as a Helm chart
├── pipelines/azure-pipelines-cd.yml
└── docs/screenshots/
```

No `modules/compute` or `modules/loadbalancer` — this project is Kubernetes-only.

---

## 3. Filling in your real configuration values

### 3.1 Copy the example vars file

```powershell
cd electrogo-platform\infra
copy terraform.tfvars.example terraform.tfvars
```

### 3.2 Edit terraform.tfvars

```hcl
mysql_admin_password    = "<a new password, 12+ chars>"
acr_name                = "<your real ACR name>"
acr_resource_group_name = "<the resource group your ACR actually lives in>"
```

Confirm the ACR name/resource group in the **Portal**: search **Container registries** → click
yours → note the exact name and the **Resource group** shown on the Overview blade.

The two private IP variables already have sensible defaults — leave them unless they collide
with something else in your subscription:
```hcl
aks_lb_private_ip        = "10.0.16.250"
nginx_ingress_private_ip = "10.0.16.251"
```

### 3.3 Confirm the Kubernetes version is actually available (Portal)

1. Portal → search **Kubernetes services** → **+ Create** → **Create a Kubernetes cluster**.
2. Basics tab → open the **Kubernetes version** dropdown for **Australia East** → confirm your
   chosen version (in `terraform.tfvars`) is listed.
3. **Cancel the wizard** — this was only a check, not a creation.

---

## 4. Provisioning everything with Terraform

Terraform itself is not the Azure CLI — it's a separate, cloud-agnostic tool, and stays exactly
as before, run from PowerShell:

```powershell
cd electrogo-platform\infra
terraform init
terraform validate
terraform plan -out=tfplan
```

Read the plan. You should see roughly 20-24 resources to add, including:
- `module.network.azurerm_private_dns_zone.internal`
- `module.network.azurerm_private_dns_zone_virtual_network_link.internal`
- `azurerm_private_dns_a_record.aks_app`, `.ingress`

...and **no** `azurerm_public_ip` resources anywhere. If you see any, stop and check
`terraform.tfvars`/`main.tf` before applying.

```powershell
terraform apply tfplan
```

Expect 12-18 minutes.

> Screenshot 02: terminal showing "Apply complete!" with resource counts →
> `02-terraform-apply-complete.png`.

### 4.1 Save the outputs you'll need later

```powershell
terraform output
```

Note: `key_vault_name`, `key_vault_secrets_provider_client_id`, `mysql_fqdn`,
`private_dns_zone_name`.

> Screenshot 03: this terminal output → `03-terraform-outputs.png`.

---

## 5. Verifying the resource group, network, and Private DNS zone (Portal)

1. Portal → **Resource groups** → `rg-electrogo-platform` → confirm everything shows
   **Succeeded**.
2. Click the **Virtual network** (`vnet-electrogo`) → **Subnets** → confirm 4 subnets exist
   (`snet-electrogo-public` shows 0 connected devices — expected, it's reserved/unused).
3. Portal → search **Private DNS zones** → `electrogo.internal` → confirm it exists.
4. Inside it → **Virtual network links** → confirm `link-electrogo-internal` shows
   `vnet-electrogo` linked, status **Completed**.
5. Left menu → overview → confirm 2 A-records exist: `@` and `aks-app` (in addition to the
   default SOA/NS records). Click into each to see the IP value directly — this is also how
   you'll check DNS values later instead of a CLI lookup command.

> Screenshot 04: the Private DNS zone's record sets list → `04-private-dns-records.png`.

---

## 6. Verifying the MySQL database (Portal)

1. Portal → **Azure Database for MySQL flexible servers** → `mysql-electrogo-prod-xxxxx`.
2. **Overview** → confirm **Status: Available**.
3. **Networking** → confirm **Private access (VNet Integration)**.
4. **Databases** → confirm `electrogo` exists.

> Screenshot 05: MySQL Overview blade → `05-mysql-overview.png`.

---

## 7. Connecting to the AKS cluster with PowerShell and verifying it

### 7.1 Get cluster credentials — the PowerShell way (replaces `az aks get-credentials`)

```powershell
Import-AzAksCredential -ResourceGroupName rg-electrogo-platform -Name aks-electrogo -Force
```

This is an **Az PowerShell** cmdlet (module `Az.Aks`), not the Azure CLI — it merges AKS
credentials into your local kubeconfig the same way `az aks get-credentials` would.

### 7.2 Verify with kubectl

```powershell
kubectl get nodes -o wide
```

> Screenshot 06: `kubectl get nodes -o wide` → `06-kubectl-get-nodes.png`.

### 7.3 Also verify in the Portal

1. Portal → your AKS cluster (`aks-electrogo`) → **Overview** → confirm **Status: Succeeded**.
2. Left menu → **Node pools** → confirm `systempool` and `userpool` both listed.
3. Left menu → **Kubernetes resources** → **Namespaces** / **Workloads** — this Portal blade
   lets you browse pods, deployments, and services visually without any command at all, useful
   as a cross-check throughout the rest of this guide.

> Screenshot 07: the AKS **Kubernetes resources → Namespaces** blade → `07-aks-portal-view.png`.

---

## 8. Verifying ACR is attached via Managed Identity (Portal)

1. Portal → your ACR → **Access control (IAM)** → **Role assignments**.
2. Confirm Role = **AcrPull**, assigned to the AKS kubelet identity.

> Screenshot 08: this role assignment → `08-acr-acrpull-roleassignment.png`.

---

## 9. Building and pushing the application image (Portal + PowerShell + Docker)

### 9.1 Enable ACR admin credentials in the Portal (replaces `az acr login`)

1. Portal → your ACR → **Settings → Access keys**.
2. Toggle **Admin user** to **Enabled**.
3. Copy the **Login server**, **Username**, and one of the **Passwords**.

> Screenshot 09: the ACR Access keys blade with Admin user enabled →
> `09-acr-access-keys.png`.

### 9.2 Log in with Docker (PowerShell)

```powershell
docker login <login-server> -u <username> -p <password>
```

`docker login` is a Docker CLI command, not the Azure CLI.

### 9.3 Build and push

```powershell
cd path\to\electrogo-test
docker build -t <login-server>/electrogo-app:v1 .
docker push <login-server>/electrogo-app:v1
```

Update the tag in `k8s/base/deployment.yaml` and `k8s/helm/electrogo-chart/values.yaml` from
`latest` to `v1`.

> Screenshot 10: Portal → ACR → **Repositories** showing `electrogo-app` with tag `v1` →
> `10-acr-repositories.png`.

**Afterward:** consider disabling the ACR admin user again (Access keys → toggle **Admin
user** off) — Managed Identity (Section 8) is what AKS actually uses to pull images at
runtime; the admin account was only needed here for your local `docker push`.

---

## 10. Namespaces

```powershell
kubectl apply -f k8s/base/namespace-dev.yaml
kubectl apply -f k8s/base/namespace-prod.yaml
kubectl get namespaces
```

> Screenshot 11: `kubectl get namespaces` → `11-namespaces.png`.

You can also confirm this visually: Portal → AKS cluster → **Kubernetes resources →
Namespaces** → both `dev` and `prod` listed.

---

## 11. ConfigMaps

```powershell
kubectl apply -f k8s/base/configmap.yaml
kubectl get configmap electrogo-config -n prod -o yaml
```

> Screenshot 12: `kubectl get configmap -n prod` → `12-configmap.png`.

Portal cross-check: AKS cluster → **Kubernetes resources → Configurations** → `Config Maps`
tab → `electrogo-config` listed with its keys visible.

---

## 12. Secrets via Key Vault and the CSI driver (Portal + kubectl)

### 12.1 Get the Terraform-generated values

```powershell
terraform output key_vault_name
terraform output key_vault_secrets_provider_client_id
```

### 12.2 Fill in the placeholders

Open `k8s/base/secretproviderclass.yaml` and replace the three `REPLACE_WITH_...`
placeholders with the real values above and your tenant ID (Portal → Microsoft Entra ID →
Overview → Tenant ID).

### 12.3 Apply

```powershell
kubectl apply -f k8s/base/secretproviderclass.yaml
```

### 12.4 Verify in the Portal

Portal → your Key Vault (name from 12.1) → **Secrets** → confirm `db-connection-string`
exists.

> Screenshot 13: the Key Vault Secrets blade → `13-keyvault-secret.png`.

---

## 13. Deployment, internal Services, and verifying the app is running

### 13.1 Apply the Deployment

```powershell
kubectl apply -f k8s/base/deployment.yaml
kubectl rollout status deployment/electrogo -n prod
kubectl get pods -n prod -w
```

Wait for all 3 replicas `1/1 Running`, then `Ctrl+C`.

> Screenshot 14: `kubectl get pods -n prod` → `14-get-pods.png`.

Portal cross-check: AKS cluster → **Kubernetes resources → Workloads** → `electrogo`
deployment shows 3/3 pods ready.

### 13.2 Apply the internal Services

```powershell
kubectl apply -f k8s/base/service-clusterip.yaml
kubectl apply -f k8s/base/service-loadbalancer.yaml
kubectl get svc -n prod
```

`EXTERNAL-IP` shows the **private** IP `10.0.16.250` directly (not `<pending>`), since it was
pinned explicitly — this is correct.

> Screenshot 15: `kubectl get svc -n prod` showing `10.0.16.250` → `15-get-svc.png`.

### 13.3 Confirm the Private DNS record — Portal, not CLI

Portal → **Private DNS zones** → `electrogo.internal` → click the `aks-app` record set →
confirm the IP value shown matches `10.0.16.250`.

> Screenshot 16: the `aks-app` record set detail pane → `16-dns-record-detail.png`.

### 13.4 Actually reach the app — from a debug pod inside the VNet

Since this is internal-only, test from inside the cluster's own VNet using a temporary pod
(kubectl, not Azure CLI):

```powershell
kubectl run -it --rm dnstest --image=busybox --restart=Never -n prod -- sh
```

Inside the pod:
```sh
nslookup aks-app.electrogo.internal
wget -qO- http://aks-app.electrogo.internal
```

> Screenshot 17: the wget output showing the ElectroGo homepage HTML →
> `17-app-response-internal.png`.

---

## 14. Ingress — internal NGINX Ingress Controller

AGIC isn't used here (Application Gateway needs a public frontend IP by default). NGINX
Ingress is used instead, internal, same fixed-IP pattern as Section 13.

### 14.1 Install NGINX Ingress Controller with an internal, fixed-IP LB

```powershell
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo update

helm install ingress-nginx ingress-nginx/ingress-nginx `
  --namespace ingress-nginx --create-namespace `
  --set controller.replicaCount=2 `
  --set controller.service.annotations."service\.beta\.kubernetes\.io/azure-load-balancer-internal"="true" `
  --set controller.service.annotations."service\.beta\.kubernetes\.io/azure-load-balancer-internal-subnet"="snet-electrogo-aks" `
  --set controller.service.annotations."service\.beta\.kubernetes\.io/azure-load-balancer-ipv4"="10.0.16.251" `
  --set controller.service.loadBalancerIP="10.0.16.251"
```

Helm is not the Azure CLI — a separate, standard Kubernetes package manager.

```powershell
kubectl get svc -n ingress-nginx
```

Confirm `EXTERNAL-IP` shows `10.0.16.251`.

> Screenshot 18: `kubectl get svc -n ingress-nginx` → `18-nginx-ingress-svc.png`.

### 14.2 Apply the Ingress manifest

```powershell
kubectl apply -f k8s/base/ingress.yaml
kubectl get ingress -n prod
```

Confirm `ADDRESS` populates with `10.0.16.251` (1-2 minutes).

> Screenshot 19: `kubectl get ingress -n prod` → `19-get-ingress.png`.

Portal cross-check: AKS cluster → **Kubernetes resources → Services and ingresses** →
`electrogo-ingress` listed with its address.

### 14.3 Verify end-to-end via the friendly name

From the debug pod (Section 13.4):
```bash
wget -qO- http://electrogo.internal
```

> Screenshot 20: this output → `20-ingress-response.png`.

---

## 15. Horizontal Pod Autoscaler

```powershell
kubectl apply -f k8s/base/hpa.yaml
kubectl get hpa -n prod
```

Optional load test from a debug pod:
```bash
kubectl run -it --rm load-generator --image=busybox --restart=Never -n prod -- \
  /bin/sh -c "while true; do wget -q -O- http://electrogo-clusterip; done"
```
Watch `kubectl get hpa -n prod -w` — replicas should climb, then delete the load generator.

> Screenshot 21: `kubectl get hpa -n prod` with real percentages → `21-get-hpa.png`.

Portal cross-check: AKS cluster → **Insights** (if enabled) or **Kubernetes resources →
Workloads** shows current replica counts alongside the HPA's target.

---

## 16. CI/CD pipeline (Azure DevOps Portal)

All setup here is done through the Azure DevOps web Portal — no CLI involved at any point.

### 16.1 Service connections

1. Azure DevOps → your project → **Project Settings** → **Service connections** →
   **New service connection**:
   - **Azure Resource Manager** → Service principal (automatic) → select your subscription and
     `rg-electrogo-platform` → name it `sc-azure-electrogo` → **Save**.
   - **Docker Registry** → Registry type: Azure Container Registry → select your ACR → name it
     `sc-acr-electrogo` → **Save**.

### 16.2 Variable group

**Pipelines → Library → + Variable group** → name it `electrogo-tf-outputs` → add:
- `TF_KEY_VAULT_NAME`
- `TF_KV_CSI_CLIENT_ID`
- `TF_TENANT_ID`

using the values from Section 4.1 / your tenant ID.

### 16.3 Environment and pipeline

1. **Pipelines → Environments → New environment** → name `aks-prod`.
2. **Pipelines → New pipeline** → **Azure Repos Git** → your repo →
   **Existing Azure Pipelines YAML file** → path `/pipelines/azure-pipelines-cd.yml`.
3. Before running: **Variables → Variable groups** → link `electrogo-tf-outputs`.
4. **Run**.

The pipeline itself still uses `az aks get-credentials` internally (inside the
`AzureCLI@2` task) since Azure DevOps' native Azure CLI task is the standard, well-supported
way to authenticate a pipeline agent — this is the one place CLI usage remains, purely because
it's running unattended inside a Microsoft-hosted agent rather than being a step you type
yourself.

> Screenshot 22: the completed pipeline run → `22-pipeline-run.png`.

---

## 17. Full documentation and screenshot package

| # | Filename | Proves |
|---|---|---|
| 00 | subscription-overview | Correct subscription/tenant |
| 01 | tfstate-container | Remote state backend exists |
| 02 | terraform-apply-complete | Full infra provisioned, no public IPs |
| 03 | terraform-outputs | Key values retrieved |
| 04 | private-dns-records | Private DNS zone with both A records |
| 05 | mysql-overview | Database available, private |
| 06 | kubectl-get-nodes | Cluster healthy |
| 07 | aks-portal-view | Kubernetes resources visible in Portal |
| 08 | acr-acrpull-roleassignment | ACR attached via Managed Identity |
| 09 | acr-access-keys | Admin credentials enabled for image push |
| 10 | acr-repositories | Image pushed |
| 11 | namespaces | dev/prod active |
| 12 | configmap | Config applied |
| 13 | keyvault-secret | Secret exists in Key Vault |
| 14 | get-pods | App pods running |
| 15 | get-svc | Internal LB with fixed private IP |
| 16 | dns-record-detail | DNS record IP confirmed via Portal |
| 17 | app-response-internal | App reachable via Private DNS, from inside VNet |
| 18 | nginx-ingress-svc | NGINX ingress internal LB up |
| 19 | get-ingress | Ingress showing internal ADDRESS |
| 20 | ingress-response | App reachable via electrogo.internal |
| 21 | get-hpa | Autoscaler reporting real metrics |
| 22 | pipeline-run | CI/CD deploying successfully |

---

## 18. Troubleshooting index

| Symptom | Cause | Fix |
|---|---|---|
| `Import-AzAksCredential` fails with an auth error | Not signed in, or wrong subscription active | Re-run `Connect-AzAccount` and `Set-AzContext` (Section 1.2) |
| `terraform apply` fails: PublicIPCountLimitReached or a policy-denial message | Subscription restricts public IPs | Confirm no `azurerm_public_ip` resources appear in `terraform plan` |
| `EXTERNAL-IP` on a Service shows `<pending>` forever | `loadBalancerIP` annotation typo, or IP already in use in that subnet | Re-check annotation keys against Section 13.2/14.1 |
| Can't `wget`/reach the app at all | Testing from outside the cluster's VNet | Expected — use a debug pod (Section 13.4) |
| `docker login` fails | ACR admin user not enabled, or wrong credentials | Re-check Section 9.1 |
| Pods `ImagePullBackOff` | Image tag not in ACR yet | Section 9 |
| Pods `CreateContainerConfigError` | SecretProviderClass placeholders not filled in | Section 12 |
| App can't connect to DB | Wrong env var name | Must be `ConnectionStrings__DefaultConnection` |
