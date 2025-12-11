#!/bin/bash
set -e

echo "=========================================="
echo "Azure Container Apps + Cosmos DB POC"
echo "=========================================="

# Step 1: Deploy infrastructure with Terraform
echo ""
echo "[Step 1/4] Deploying Azure infrastructure..."
cd ../terraform
terraform init
terraform apply -auto-approve

# Get outputs
ACR_SERVER=$(terraform output -raw acr_login_server)
ACR_USER=$(terraform output -raw acr_admin_username)
ACR_PASS=$(terraform output -raw acr_admin_password)
RESOURCE_GROUP=$(terraform output -raw resource_group_name)

echo ""
echo "[Step 2/4] Building and pushing Docker image..."
cd ../app

# Login to ACR
echo "$ACR_PASS" | docker login "$ACR_SERVER" -u "$ACR_USER" --password-stdin

# Build and push
docker build -t "$ACR_SERVER/cosmos-poc:latest" .
docker push "$ACR_SERVER/cosmos-poc:latest"

echo ""
echo "[Step 3/4] Seeding Cosmos DB with sample data..."
cd ../scripts
chmod +x seed-cosmos.sh
./seed-cosmos.sh

echo ""
echo "[Step 4/4] Updating Container App with our image..."
cd ../terraform

# Get Container App name
CA_NAME="ca-cosmospoc"

# Update Container App with our image from ACR
az containerapp update \
  --name "$CA_NAME" \
  --resource-group "$RESOURCE_GROUP" \
  --image "$ACR_SERVER/cosmos-poc:latest"

echo ""
echo "Waiting for Container App to be ready..."
sleep 10

# Check the revision status
az containerapp revision list \
  --name "$CA_NAME" \
  --resource-group "$RESOURCE_GROUP" \
  --query "[0].{name:name, status:properties.runningState}" \
  -o table

echo ""
echo "=========================================="
echo "Deployment Complete!"
echo "=========================================="
terraform output
echo ""
echo "View logs in Azure Portal:"
echo "  1. Go to Azure Portal"
echo "  2. Navigate to Container Apps -> ca-cosmospoc"
echo "  3. Click 'Log stream' in the left menu"
echo ""
echo "Or use CLI:"
echo "  az containerapp logs show -n ca-cosmospoc -g $RESOURCE_GROUP --follow"
echo "=========================================="
