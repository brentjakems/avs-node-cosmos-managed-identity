# Azure Container Apps + Cosmos DB POC

Simple proof-of-concept: Node.js app on Azure Container Apps querying Cosmos DB using Managed Identity.

## Prerequisites

- Azure CLI (`az`) logged in
- Terraform
- Docker
- Node.js (for seeding script)

## Quick Deploy

```bash
cd scripts
chmod +x deploy.sh seed-cosmos.sh
./deploy.sh
```

## What Gets Created

| Resource | Name | Purpose |
|----------|------|---------|
| Resource Group | rg-cosmos-aca-poc | Contains all resources |
| Cosmos DB Account | cosmos-cosmospoc | NoSQL database |
| Cosmos DB Database | sampledb | Database |
| Cosmos DB Container | items | Collection (partition key: /category) |
| Container Apps Environment | cae-cosmospoc | Hosting environment |
| Container App | ca-cosmospoc | Runs the Node.js app |
| Container Registry | acrcosmospoc | Stores Docker image |
| User Assigned Identity | mi-cosmospoc | For Cosmos DB access |
| Log Analytics Workspace | law-cosmospoc | For streaming logs |

## How It Works

1. **Managed Identity**: The Container App uses a User Assigned Managed Identity
2. **Cosmos DB RBAC**: The identity has `Cosmos DB Data Contributor` role (custom role with read/write permissions)
3. **No Connection Strings**: The Node.js app authenticates using `DefaultAzureCredential` with the managed identity
4. **Health Checks**: HTTP server on port 3000 responds to health probes
5. **Retry Logic**: Built-in retry with exponential backoff for managed identity propagation

## View Logs

### Azure Portal
1. Go to Azure Portal
2. Navigate to **Container Apps** → **ca-cosmospoc**
3. Click **Log stream** in the left menu

### CLI
```bash
az containerapp logs show -n ca-cosmospoc -g rg-cosmos-aca-poc --follow
```

### Expected Output
```
===========================================
Cosmos DB + Container Apps POC Starting...
===========================================
Cosmos Endpoint: https://cosmos-cosmospoc.documents.azure.com:443/
Database: sampledb
Container: items
Managed Identity Client ID: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
HTTP Port: 3000
===========================================
[INFO] HTTP server listening on port 3000
[INFO] Starting initial Cosmos DB query with retry logic...

[INFO] Connected to Cosmos DB using Managed Identity!
[INFO] Querying all items from Cosmos DB...

===========================================
Found 5 items in Cosmos DB:
===========================================

Item 1:
  ID: item1
  Name: Laptop
  Category: electronics
  Price: $999.99
  In Stock: true
-------------------------------------------
Item 2:
  ID: item2
  Name: Smartphone
  Category: electronics
  Price: $699.99
  In Stock: true
-------------------------------------------
...

[SUCCESS] Query completed successfully!
```

## Manual Deployment Steps

### 1. Deploy Infrastructure
```bash
cd terraform
terraform init
terraform apply
```

### 2. Build and Push Container Image
```bash
cd app
ACR_SERVER=$(cd ../terraform && terraform output -raw acr_login_server)
ACR_PASS=$(cd ../terraform && terraform output -raw acr_admin_password)
ACR_USER=$(cd ../terraform && terraform output -raw acr_admin_username)

echo "$ACR_PASS" | docker login "$ACR_SERVER" -u "$ACR_USER" --password-stdin
docker build -t "$ACR_SERVER/cosmos-poc:latest" .
docker push "$ACR_SERVER/cosmos-poc:latest"
```

### 3. Seed Cosmos DB
```bash
cd scripts
./seed-cosmos.sh
```

### 4. Update Container App with Image
```bash
az containerapp update \
  --name ca-cosmospoc \
  --resource-group rg-cosmos-aca-poc \
  --image "$ACR_SERVER/cosmos-poc:latest"
```

## Endpoints

Once deployed, the Container App exposes:
- `/` or `/health` - Health check (returns JSON with status)
- `/items` - Returns cached Cosmos DB items as JSON

## Cleanup

```bash
cd terraform
terraform destroy
```

## Architecture

```
┌──────────────────────┐
│   Azure Container    │
│   Apps Environment   │
│  ┌────────────────┐  │
│  │  Container App │  │
│  │  (Node.js)     │──────► Managed Identity
│  │  Port 3000     │  │            │
│  └────────────────┘  │            │ RBAC
└──────────────────────┘            │
         │                          ▼
         │              ┌───────────────────┐
         │              │    Cosmos DB      │
         └──────────────│  (SQL API)        │
           HTTP/HTTPS   │  - sampledb       │
                        │  - items container│
                        └───────────────────┘
                                  │
                                  │
                        ┌─────────▼─────────┐
                        │  Log Analytics    │
                        │  (Streaming Logs) │
                        └───────────────────┘
```

## Files

```
avsAcaCosmos/
├── app/
│   ├── Dockerfile       # Container image definition
│   ├── index.js         # Node.js app with HTTP server
│   └── package.json     # Dependencies (@azure/cosmos, @azure/identity)
├── terraform/
│   ├── main.tf          # All Azure infrastructure
│   ├── variables.tf     # Configurable values
│   └── outputs.tf       # Output values (URLs, credentials)
├── scripts/
│   ├── deploy.sh        # One-command deployment
│   └── seed-cosmos.sh   # Seeds sample data to Cosmos DB
├── .gitignore
└── README.md
```
