#!/usr/bin/env bash
# stop the script immediately if any command fails
set -e

# create and use a timestamped log file
LOG_FILE="deploy_$(date +%Y%m%d).log"
exec > >(tee -a "$LOG_FILE") 2>&1

# --- Trap unexpected errors ---
trap 'echo "❌ Script failed at line $LINENO. Check $LOG_FILE for details."; exit 1' ERR

echo "=== Docker App Deployment ==="

# --- STEP 1: Collect user inputs ---

# Git info
read -p "Git Repository URL: " GIT_URL
read -p "Personal Access Token (PAT): " PAT
read -p "Git branch (press Enter for main): " BRANCH
BRANCH=${BRANCH:-main}

# Remote server details
read -p "Remote server username: " USER
read -p "Server IP address: " SERVER_IP
read -p "Path to your SSH private key: " SSH_KEY

# Application details
read -p "Internal application port (e.g. 5000): " APP_PORT

# --- STEP 2: Clone the repository or update ---

# extract repo name from URL 
REPO_NAME=$(basename -s .git "$GIT_URL")

echo "Cloning repository..."

# if the folder already exists, pull latest changes
if [ -d "$REPO_NAME" ]; then
  echo "Repository already exists. Pulling latest changes..."
  cd "$REPO_NAME"
  git pull origin "$BRANCH"
else
  # use PAT to authenticate cloning
  AUTH_URL=${GIT_URL/https:\/\//https:\/\/$PAT@}
  git clone -b "$BRANCH" "$AUTH_URL"
  cd "$REPO_NAME"
fi

echo "Switched to repository folder: $(pwd)"


# --- STEP 3: Verify Docker setup files ---

echo "Checking for Dockerfile or docker-compose.yml..."

if [[ -f "Dockerfile" ]]; then
  echo "✅ Dockerfile found. Proceeding with deployment setup."
elif [[ -f "docker-compose.yml" ]]; then
  echo "✅ docker-compose.yml found. Proceeding with deployment setup."
else
  echo "❌ Error: No Dockerfile or docker-compose.yml found in this repository."
  echo "Please ensure the project is Dockerized before deploying."
  exit 3
fi


# --- STEP 4: SSH into Remote Server and test connectivity ---

echo "Testing SSH connection to $USER@$SERVER_IP..."

# dry-run: check SSH connectivity without running real commands
ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 "$USER@$SERVER_IP" "echo SSH connection successful"

if [ $? -eq 0 ]; then
  echo "✅ SSH connection works. Ready to run remote commands."
else
  echo "❌ SSH connection failed. Please check your username, IP, or key path."
  exit 4
fi

echo "Checking server connectivity..."

# 1️⃣ ping the server (just 2 packets)
if ping -c 2 "$SERVER_IP" >/dev/null 2>&1; then
  echo "✅ Server is reachable via ping."
else
  echo "❌ Server is not reachable. Check IP or network."
  exit 4
fi

echo "Testing SSH connection to $USER@$SERVER_IP..."

# 2️⃣ SSH dry-run (non-interactive)
ssh -i "$SSH_KEY" -o BatchMode=yes -o StrictHostKeyChecking=no -o ConnectTimeout=5 "$USER@$SERVER_IP" "echo SSH connection successful"

if [ $? -eq 0 ]; then
  echo "✅ SSH connection works. Ready to run remote commands."
else
  echo "❌ SSH connection failed. Please check username, IP, or key path."
  exit 4
fi


# --- STEP 5: Prepare Remote Environment ---

echo "Preparing remote environment on $SERVER_IP..."

ssh -i "$SSH_KEY" "$USER@$SERVER_IP" bash << 'EOF'
set -e

echo "1️⃣ Updating system packages..."
sudo apt update -y && sudo apt upgrade -y

echo "2️⃣ Installing Docker if missing..."
if ! command -v docker >/dev/null 2>&1; then
  sudo apt install -y docker.io
fi

echo "3️⃣ Installing Docker Compose if missing..."
if ! command -v docker-compose >/dev/null 2>&1; then
  sudo apt install -y docker-compose
fi

echo "4️⃣ Installing Nginx if missing..."
if ! command -v nginx >/dev/null 2>&1; then
  sudo apt install -y nginx
fi

echo "5️⃣ Adding user to Docker group (if not already)..."
if ! groups $USER | grep &>/dev/null "\bdocker\b"; then
  sudo usermod -aG docker $USER
fi

echo "6️⃣ Enabling and starting services..."
sudo systemctl enable docker nginx
sudo systemctl start docker nginx

echo "7️⃣ Confirming installation versions..."
docker --version
docker-compose --version
nginx -v

echo "✅ Remote environment ready."
EOF


# --- STEP 6: Deploy Dockerized Application ---

echo "Deploying Dockerized Application to $SERVER_IP..."

# Use rsync to transfer project files (efficient, idempotent)
rsync -avz -e "ssh -i $SSH_KEY" ./ "$USER@$SERVER_IP:~/app-deploy"

ssh -i "$SSH_KEY" "$USER@$SERVER_IP" bash << EOF
set -e

cd ~/app-deploy

# Decide whether to use docker-compose or plain docker
if [ -f "docker-compose.yml" ]; then
  echo "Using docker-compose to build and run containers..."
  docker-compose up -d --build
else
  echo "Using Dockerfile to build and run container..."
  IMAGE_NAME=my-app
  docker build -t \$IMAGE_NAME .
  # stop/remove old container if exists
  if docker ps -a --format '{{.Names}}' | grep -q '^my-app\$'; then
    docker stop my-app
    docker rm my-app
  fi
  docker run -d -p 5000:80 --name my-app \$IMAGE_NAME
fi

echo "✅ Containers are running. Checking status..."

# List running containers
docker ps

# Show logs (last 20 lines)
docker logs --tail 20 my-app || true

EOF


 
# --- STEP 7: Configure Nginx as a Reverse Proxy ---

echo "Configuring Nginx as reverse proxy..."

ssh -i "$SSH_KEY" "$USER@$SERVER_IP" bash << 'EOF'
set -e

# Define Nginx site config path
NGINX_CONF="/etc/nginx/sites-available/app"

# Create or overwrite config dynamically
sudo tee $NGINX_CONF > /dev/null << EOC
server {
    listen 80;
    server_name _;

    location / {
        proxy_pass http://localhost:5000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOC

# Enable site
sudo ln -sf $NGINX_CONF /etc/nginx/sites-enabled/app

# Test Nginx config
sudo nginx -t

# Reload Nginx
sudo systemctl reload nginx

echo "✅ Nginx reverse proxy configured. App accessible on port 80."
EOF


# --- STEP 8: Validate Deployment ---
echo "Validating deployment..."

ssh -i "$SSH_KEY" "$USER@$SERVER_IP" bash << EOF
set -e

# 1️⃣ Docker service check
if systemctl is-active --quiet docker; then
  echo "✅ Docker service is running."
else
  echo "❌ Docker service is NOT running."
fi

# 2️⃣ Container health
if docker ps --format '{{.Names}}' | grep -q '^my-app\$'; then
  echo "✅ Container 'my-app' is running."
else
  echo "❌ Container 'my-app' is NOT running."
fi

# 3️⃣ Nginx check
if curl -s -o /dev/null -w "%{http_code}" http://localhost | grep -q '^200$'; then
  echo "✅ Nginx is proxying correctly."
else
  echo "❌ Nginx proxy failed."
fi
EOF


# --- STEP 10: Idempotency & Cleanup ---

# Function to stop/remove old containers safely
cleanup_containers() {
  echo "Stopping and removing old containers..."
  if docker ps -a --format '{{.Names}}' | grep -q '^my-app$'; then
    docker stop my-app
    docker rm my-app
    echo "✅ Old container removed."
  else
    echo "No old container to remove."
  fi
}

# Function to remove deployed resources if --cleanup flag is provided
if [ "$1" == "--cleanup" ]; then
  echo "Cleanup mode activated..."
  cleanup_containers

  # Optional: remove image
  if docker images -q my-app >/dev/null 2>&1; then
    docker rmi my-app
    echo "✅ Docker image removed."
  fi

  # Optional: remove remote app directory
  ssh -i "$SSH_KEY" "$USER@$SERVER_IP" "rm -rf ~/app-deploy && echo '✅ Remote app directory removed.'"

  echo "Cleanup completed."
  exit 0
fi

# Ensure Nginx config is idempotent (already done in Step 7)
# Use ln -sf to overwrite symlink safely, no duplicates

# Stop/remove old container before redeploying
cleanup_containers
