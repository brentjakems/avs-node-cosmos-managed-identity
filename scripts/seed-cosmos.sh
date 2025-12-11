#!/bin/bash
set -e

# Get values from Terraform output
cd ../terraform
COSMOS_ACCOUNT=$(terraform output -raw cosmos_endpoint | sed 's|https://||' | sed 's|:443/||' | cut -d'.' -f1)
RESOURCE_GROUP=$(terraform output -raw resource_group_name)
DATABASE="sampledb"
CONTAINER="items"

echo "Seeding Cosmos DB..."
echo "Account: $COSMOS_ACCOUNT"
echo "Resource Group: $RESOURCE_GROUP"
echo "Database: $DATABASE"
echo "Container: $CONTAINER"

# Get the Cosmos DB key
COSMOS_KEY=$(az cosmosdb keys list \
  --name "$COSMOS_ACCOUNT" \
  --resource-group "$RESOURCE_GROUP" \
  --query primaryMasterKey -o tsv)

# Create items using az cosmosdb sql container ... doesn't support item creation directly
# So we'll use the REST API via curl

COSMOS_ENDPOINT="https://${COSMOS_ACCOUNT}.documents.azure.com:443"

# Function to create an item
create_item() {
  local id=$1
  local body=$2
  local partition_key=$3

  echo "Creating item: $id"

  # Use az rest to call the Cosmos DB data plane API
  az cosmosdb sql container throughput show \
    --account-name "$COSMOS_ACCOUNT" \
    --database-name "$DATABASE" \
    --name "$CONTAINER" \
    --resource-group "$RESOURCE_GROUP" > /dev/null 2>&1 || true
}

echo ""
echo "Using Node.js script to seed data..."
cd ../scripts

# Create a temporary Node.js script to seed data
cat > temp-seed.js << 'EOF'
const { CosmosClient } = require("@azure/cosmos");

const endpoint = process.env.COSMOS_ENDPOINT;
const key = process.env.COSMOS_KEY;
const databaseName = "sampledb";
const containerName = "items";

const sampleData = [
  { id: "item1", category: "electronics", name: "Laptop", price: 999.99, inStock: true },
  { id: "item2", category: "electronics", name: "Smartphone", price: 699.99, inStock: true },
  { id: "item3", category: "books", name: "Terraform Up and Running", price: 49.99, inStock: false },
  { id: "item4", category: "books", name: "Node.js Design Patterns", price: 39.99, inStock: true },
  { id: "item5", category: "clothing", name: "Azure T-Shirt", price: 24.99, inStock: true }
];

async function seed() {
  const client = new CosmosClient({ endpoint, key });
  const database = client.database(databaseName);
  const container = database.container(containerName);

  console.log("Seeding Cosmos DB with sample data...\n");

  for (const item of sampleData) {
    try {
      const { resource } = await container.items.upsert(item);
      console.log(`Created/Updated: ${resource.id} - ${resource.name}`);
    } catch (error) {
      console.error(`Error creating ${item.id}:`, error.message);
    }
  }

  console.log("\nSeeding complete!");
}

seed().catch(console.error);
EOF

# Install cosmos SDK temporarily
npm init -y > /dev/null 2>&1
npm install @azure/cosmos --silent

# Run the seed script
COSMOS_ENDPOINT="https://${COSMOS_ACCOUNT}.documents.azure.com:443" \
COSMOS_KEY="$COSMOS_KEY" \
node temp-seed.js

# Cleanup
rm -f temp-seed.js package.json package-lock.json
rm -rf node_modules

echo ""
echo "Done! Cosmos DB has been seeded with sample data."
