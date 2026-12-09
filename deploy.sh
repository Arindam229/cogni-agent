#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -e

# Navigate to script directory
cd "$(dirname "$0")"

# Ensure NVM Node/PM2 is available in non-interactive shells
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

echo "🚀 Starting Agent Deployment..."

# --- Python Environment Setup ---

BOOTSTRAP_DIR="$HOME/cogni_miniconda"
PYTHON_EXEC="python3"

# Check if we have a supported Python (3.9 - 3.12)
if command -v python3.12 &> /dev/null; then
    PYTHON_EXEC="python3.12"
elif command -v python3.11 &> /dev/null; then
    PYTHON_EXEC="python3.11"
elif command -v python3.10 &> /dev/null; then
    PYTHON_EXEC="python3.10"
elif command -v python3.9 &> /dev/null; then
    PYTHON_EXEC="python3.9"
fi

# Function to check version logic (3.9 - 3.12 required for pydantic<2.7 wheels)
check_python_version() {
    $1 -c "import sys; exit(0 if (3, 9) <= sys.version_info[:2] <= (3, 12) else 1)" &> /dev/null
}

if ! check_python_version "$PYTHON_EXEC"; then
    echo "⚠️  System Python ($($PYTHON_EXEC --version 2>/dev/null || echo missing)) is outside 3.9-3.12."

    # Check if we already installed Miniconda
    if [ -f "$BOOTSTRAP_DIR/bin/python3" ]; then
        echo "✅ Using existing Miniconda at $BOOTSTRAP_DIR"
        PYTHON_EXEC="$BOOTSTRAP_DIR/bin/python3"
    else
        echo "📦 Bootstrapping Miniconda (Local Python 3.9 Installation)..."
        wget https://repo.anaconda.com/miniconda/Miniconda3-py39_4.12.0-Linux-x86_64.sh -O miniconda.sh
        bash miniconda.sh -b -p "$BOOTSTRAP_DIR"
        rm miniconda.sh
        PYTHON_EXEC="$BOOTSTRAP_DIR/bin/python3"
        echo "✅ Miniconda installed!"
    fi
fi

echo "Using Python: $($PYTHON_EXEC --version)"

# --- Deployment ---

# 1. Pull latest changes without wiping local deploy.sh compatibility fixes
echo "📥 Pulling latest changes from main..."
git fetch origin
git merge --ff-only origin/main

# 2. Setup/Update Virtual Environment (using the good python)
if [ -d "venv" ] && [ -f "venv/bin/python" ]; then
    VENV_VER=$(./venv/bin/python --version)
    DESIRED_VER=$($PYTHON_EXEC --version)

    if [ "$VENV_VER" != "$DESIRED_VER" ]; then
        echo "⚠️  Existing venv is ($VENV_VER), but we need ($DESIRED_VER)."
        echo "♻️  Recreating venv..."
        rm -rf venv
    fi
fi

if [ ! -d "venv" ]; then
    echo "🐍 Creating virtual environment..."
    $PYTHON_EXEC -m venv venv
fi

echo "🔌 Activating venv..."
source venv/bin/activate

# Ensure pip is up to date inside venv
pip install --upgrade pip

# 3. Install Dependencies
echo "📦 Installing requirements..."
pip install -r requirements.txt

# 4. Restart PM2 Process
echo "🔄 Restarting PM2 process..."
if pm2 list | grep -q "cogni-agent"; then
    pm2 delete cogni-agent
fi

pm2 start ecosystem.config.js --interpreter ./venv/bin/python
pm2 save

echo "✅ Deployment Complete!"
