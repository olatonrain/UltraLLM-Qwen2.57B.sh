#!/bin/bash
# Lanre's High-Scalability Remote AI Brain - 2026 Edition
# Target: Speed, Precision, Profitability (Node Ops)

set -e

# 1. Permanent 8GB Swap Activation (One-Time Host Setup)
echo "--- STEP 0: DOUBLING VIRTUAL RAM (8GB SWAP) ---"
if [ ! -f /swapfile ]; then
    echo "Creating swapfile... this ensures the 5.3GB model loads safely."
    fallocate -l 8G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=8192
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' | tee -a /etc/fstab
    
    # Optimize Swappiness (Force system to use RAM first, Swap second)
    sysctl vm.swappiness=10
    grep -q 'vm.swappiness' /etc/sysctl.conf || echo 'vm.swappiness=10' | tee -a /etc/sysctl.conf
    echo "Swap successfully activated and optimized."
else
    echo "Swapfile already exists. Skipping."
fi

# 2. System & Docker Setup
echo ""
echo "--- STEP 1: INITIALIZING DEPENDENCIES ---"
apt update && apt upgrade -y
apt install -y curl gnupg ufw gawk

if ! command -v docker &> /dev/null; then
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
    apt update && apt install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
fi

# 3. Interactive Resource Configuration
echo ""
echo "--- STEP 2: AI RESOURCE LIMITS ---"
read -p "[CPU Limit] Max cores (Sample: 3.5) [3.5]: " CPU_LIMIT
CPU_LIMIT=${CPU_LIMIT:-3.5}
read -p "[RAM Limit] Max memory (Sample: 7.2G) [7.2G]: " MEM_LIMIT
MEM_LIMIT=${MEM_LIMIT:-7.2G}
read -p "[Port] External port [11434]: " EXT_PORT
EXT_PORT=${EXT_PORT:-11434}

echo ""
echo "--- STEP 3: OLLAMA OPTIMIZATIONS ---"
read -p "[Keep Alive] RAM retention [10m]: " KEEP_ALIVE
KEEP_ALIVE=${KEEP_ALIVE:-10m}
read -p "[Parallel] Concurrent requests [1]: " NUM_PARALLEL
NUM_PARALLEL=${NUM_PARALLEL:-1}
read -p "[KV Cache] (q4_0 is recommended for speed) [q4_0]: " KV_CACHE
KV_CACHE=${KV_CACHE:-q4_0}
read -p "[Max Models] Max loaded at once [1]: " MAX_MODELS
MAX_MODELS=${MAX_MODELS:-1}

# 4. Docker Compose Generation
mkdir -p /opt/ollama
cat <<EOF > /opt/ollama/docker-compose.yml
version: '3.8'
services:
  ollama:
    image: ollama/ollama:latest
    container_name: ollama_remote
    restart: always
    ports:
      - "$EXT_PORT:11434"
    environment:
      - OLLAMA_HOST=0.0.0.0
      - OLLAMA_KEEP_ALIVE=$KEEP_ALIVE
      - OLLAMA_NUM_PARALLEL=$NUM_PARALLEL
      - OLLAMA_KV_CACHE_TYPE=$KV_CACHE
      - OLLAMA_MAX_LOADED_MODELS=$MAX_MODELS
    deploy:
      resources:
        limits:
          cpus: '$CPU_LIMIT'
          memory: $MEM_LIMIT
EOF

cd /opt/ollama
docker compose up -d
sleep 3

# 5. Smart Model Management
echo ""
echo "--- STEP 4: MODEL MANAGEMENT ---"
EXISTING_MODELS=($(docker exec ollama_remote ollama list | gawk 'NR>1 {print $1}'))
if [ ${#EXISTING_MODELS[@]} -gt 0 ]; then
    echo "Found: ${EXISTING_MODELS[*]}"
    echo "1) Remove ALL | 2) Remove SPECIFIC | 3) KEEP ALL"
    read -p "Option (1/2/3): " CLEANUP_CHOICE
    if [ "$CLEANUP_CHOICE" == "1" ]; then
        for m in "${EXISTING_MODELS[@]}"; do docker exec ollama_remote ollama rm "$m"; done
    elif [ "$CLEANUP_CHOICE" == "2" ]; then
        for i in "${!EXISTING_MODELS[@]}"; do echo "[$i] ${EXISTING_MODELS[$i]}"; done
        read -p "Index: " MOD_INDEX
        docker exec ollama_remote ollama rm "${EXISTING_MODELS[$MOD_INDEX]}"
    fi
fi

# 6. Pull Model & Security
echo ""
read -p "Install model [qwen2.5:7b-instruct-q4_K_M]: " TARGET_MODEL
TARGET_MODEL=${TARGET_MODEL:-qwen2.5:7b-instruct-q4_K_M}
docker exec -it ollama_remote ollama pull $TARGET_MODEL

echo ""
echo "--- STEP 5: SECURITY (UFW) ---"
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
while true; do
    read -p "Enter n8n Server IP (e.g. 109.199.106.44): " N8N_IP
    if [[ $N8N_IP =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        ufw allow from "$N8N_IP" to any port $EXT_PORT comment 'n8n Remote Access'
        echo "y" | ufw enable
        break
    else
        echo "Invalid IP format."
    fi
done

echo "-------------------------------------------------------"
echo "BRAIN ONLINE: http://$(curl -s ifconfig.me):$EXT_PORT"
echo "Model: $TARGET_MODEL | Virtual RAM: ~16GB (8GB+8GB Swap)"
echo "-------------------------------------------------------"
