# Dockerized Web App Deployment – Stage 1

This project demonstrates how I deployed a simple web application using **Docker**, **Nginx**, and **Bash automation** on an **AWS Ubuntu EC2 instance**.

---

## 🚀 Project Overview
I automated the full setup of a Dockerized app, configured Nginx as a reverse proxy, and validated accessibility via the public IP:  
👉 **http://3.90.0.250**

The deployment process was managed using a single Bash script (`deploy.sh`) designed for idempotency and logging.

---

## 🧩 Key Steps

### 1. Prepare the Remote Environment
- Updated all system packages.  
- Installed **Docker**, **Docker Compose**, and **Nginx**.  
- Added the user to the Docker group and enabled required services.

### 2. Deploy the Application
- Transferred project files to the remote host.  
- Built and ran containers using `docker-compose up -d`.  
- Verified container health and logs.

### 3. Configure Nginx Reverse Proxy
- Forwarded HTTP traffic on port 80 to the container’s internal port.  
- Tested Nginx configuration and reloaded the service successfully.  
- Verified app accessibility through `curl` and browser access.

### 4. Logging and Error Handling
- Added timestamped log files (e.g., `deploy_YYYYMMDD.log`).  
- Implemented exit codes and traps for safe script termination.

### 5. Idempotency and Cleanup
- The script can re-run safely without breaking existing setups.  
- Automatically stops and removes old containers if necessary.

---

## ⚙️ Tech Stack
- **Ubuntu 24.04 LTS**
- **Docker & Docker Compose**
- **Nginx**
- **Bash Automation**

---

## ✅ Verification
- Docker service: **Running**
- App container: **Healthy**
- Nginx proxy: **Active and forwarding traffic**
- Accessible via: [http://3.90.0.250](http://3.90.0.250)

---

## 🧾 Author
**Oluwaferanmi Timilehin Akintilerewa**  
Cloud Engineer | DevOps Enthusiast  

