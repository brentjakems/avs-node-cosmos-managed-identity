const http = require("http");
const { CosmosClient } = require("@azure/cosmos");
const { DefaultAzureCredential } = require("@azure/identity");

// Configuration from environment variables
const endpoint = process.env.COSMOS_ENDPOINT;
const databaseName = process.env.COSMOS_DATABASE;
const containerName = process.env.COSMOS_CONTAINER;
const clientId = process.env.AZURE_CLIENT_ID;
const port = process.env.PORT || 3000;

// Store last query result for health endpoint
let lastQueryResult = null;
let lastQueryTime = null;
let isHealthy = false;

console.log("===========================================");
console.log("Cosmos DB + Container Apps POC Starting...");
console.log("===========================================");
console.log(`Cosmos Endpoint: ${endpoint}`);
console.log(`Database: ${databaseName}`);
console.log(`Container: ${containerName}`);
console.log(`Managed Identity Client ID: ${clientId}`);
console.log(`HTTP Port: ${port}`);
console.log("===========================================");

// Retry helper with exponential backoff
async function retry(fn, maxRetries = 5, initialDelay = 2000) {
  for (let attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      return await fn();
    } catch (error) {
      if (attempt === maxRetries) {
        throw error;
      }
      const delay = initialDelay * Math.pow(2, attempt - 1);
      console.log(`[RETRY] Attempt ${attempt} failed: ${error.message}`);
      console.log(`[RETRY] Waiting ${delay}ms before retry ${attempt + 1}/${maxRetries}...`);
      await new Promise(resolve => setTimeout(resolve, delay));
    }
  }
}

async function queryCosmosDB() {
  try {
    // Create credential using managed identity
    const credential = new DefaultAzureCredential({
      managedIdentityClientId: clientId
    });

    // Create Cosmos client with managed identity
    const client = new CosmosClient({
      endpoint,
      aadCredentials: credential
    });

    console.log("\n[INFO] Connected to Cosmos DB using Managed Identity!");

    // Get database and container references
    const database = client.database(databaseName);
    const container = database.container(containerName);

    // Query all items
    console.log("\n[INFO] Querying all items from Cosmos DB...\n");

    const querySpec = {
      query: "SELECT * FROM c"
    };

    const { resources: items } = await container.items
      .query(querySpec)
      .fetchAll();

    console.log("===========================================");
    console.log(`Found ${items.length} items in Cosmos DB:`);
    console.log("===========================================\n");

    items.forEach((item, index) => {
      console.log(`Item ${index + 1}:`);
      console.log(`  ID: ${item.id}`);
      console.log(`  Name: ${item.name}`);
      console.log(`  Category: ${item.category}`);
      console.log(`  Price: $${item.price}`);
      console.log(`  In Stock: ${item.inStock}`);
      console.log("-------------------------------------------");
    });

    console.log("\n[SUCCESS] Query completed successfully!");
    console.log("===========================================\n");

    // Update health status
    lastQueryResult = items;
    lastQueryTime = new Date().toISOString();
    isHealthy = true;

    return items;
  } catch (error) {
    console.error("\n[ERROR] Failed to query Cosmos DB:");
    console.error(error.message);
    console.error(error.stack);
    isHealthy = false;
    throw error;
  }
}

// Simple HTTP server for health checks and status
const server = http.createServer((req, res) => {
  if (req.url === "/health" || req.url === "/") {
    res.writeHead(isHealthy ? 200 : 503, { "Content-Type": "application/json" });
    res.end(JSON.stringify({
      status: isHealthy ? "healthy" : "unhealthy",
      lastQueryTime,
      itemCount: lastQueryResult ? lastQueryResult.length : 0
    }));
  } else if (req.url === "/items") {
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify(lastQueryResult || []));
  } else {
    res.writeHead(404);
    res.end("Not Found");
  }
});

// Main function
async function main() {
  // Start HTTP server first (so health checks work during startup)
  server.listen(port, () => {
    console.log(`[INFO] HTTP server listening on port ${port}`);
    console.log(`[INFO] Health endpoint: http://localhost:${port}/health`);
  });

  // Initial query with retry (managed identity can take a moment to propagate)
  console.log("\n[INFO] Starting initial Cosmos DB query with retry logic...");
  console.log("[INFO] (Managed identity may take a few seconds to propagate)\n");

  try {
    await retry(queryCosmosDB, 5, 3000);
  } catch (error) {
    console.error("[ERROR] Initial query failed after all retries:", error.message);
    console.error("[INFO] Will continue retrying in background...");
  }

  // Keep querying periodically
  setInterval(async () => {
    console.log("\n[INFO] Running periodic query...");
    try {
      await queryCosmosDB();
    } catch (error) {
      console.error("[ERROR] Periodic query failed:", error.message);
    }
  }, 30000); // Every 30 seconds
}

main().catch((error) => {
  console.error("[FATAL] Application failed to start:", error);
  process.exit(1);
});
