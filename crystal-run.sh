#!/usr/bin/env bash

# crystal-run.sh - Safely kill and restart claude-mem worker service
# This script ensures clean startup by terminating existing instances before launch

set -euo pipefail

# Color output for better visibility
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Script configuration
WORKER_NAME="claude-mem-worker"
WORKER_PORT="${CLAUDE_MEM_WORKER_PORT:-37777}"

# Helper functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Kill existing instances
kill_existing_instances() {
    log_info "Checking for existing instances..."

    # Check PM2 instances
    if command -v pm2 &> /dev/null; then
        if pm2 list | grep -q "$WORKER_NAME"; then
            log_info "Found PM2 process '$WORKER_NAME', stopping..."
            pm2 delete "$WORKER_NAME" 2>/dev/null || true
            log_success "PM2 process stopped"
        fi
    fi

    # Check for processes on the worker port
    if command -v lsof &> /dev/null; then
        local pid=$(lsof -ti:$WORKER_PORT 2>/dev/null || true)
        if [ -n "$pid" ]; then
            log_info "Found process on port $WORKER_PORT (PID: $pid), killing..."
            kill -9 $pid 2>/dev/null || true
            log_success "Process on port $WORKER_PORT terminated"
        fi
    elif command -v netstat &> /dev/null; then
        # Fallback for systems without lsof
        local pid=$(netstat -tulpn 2>/dev/null | grep ":$WORKER_PORT" | awk '{print $7}' | cut -d/ -f1 || true)
        if [ -n "$pid" ]; then
            log_info "Found process on port $WORKER_PORT (PID: $pid), killing..."
            kill -9 $pid 2>/dev/null || true
            log_success "Process on port $WORKER_PORT terminated"
        fi
    fi

    # Check for any node processes running worker-service.cjs
    local worker_pids=$(pgrep -f "worker-service.cjs" || true)
    if [ -n "$worker_pids" ]; then
        log_info "Found worker service processes, killing..."
        echo "$worker_pids" | xargs kill -9 2>/dev/null || true
        log_success "Worker service processes terminated"
    fi

    # Give processes time to terminate
    sleep 1
}

# Build the project
build_project() {
    log_info "Building project..."
    if npm run build; then
        log_success "Build completed"
    else
        log_error "Build failed"
        exit 1
    fi
}

# Start the worker service
start_worker() {
    log_info "Starting worker service..."
    if npm run worker:start; then
        log_success "Worker service started"

        # Wait a moment and check status
        sleep 2
        if pm2 list | grep -q "$WORKER_NAME.*online"; then
            log_success "Worker service is running on port $WORKER_PORT"
            pm2 list
        else
            log_warning "Worker may not have started correctly, checking logs..."
            npm run worker:logs
        fi
    else
        log_error "Failed to start worker service"
        exit 1
    fi
}

# Main execution
main() {
    echo ""
    log_info "🚀 Crystal Run - Claude-Mem Launcher"
    echo ""

    # Step 1: Kill existing instances
    kill_existing_instances

    # Step 2: Build the project
    build_project

    # Step 3: Start the worker
    start_worker

    echo ""
    log_success "✨ Claude-Mem is ready!"
    echo ""
    log_info "Commands:"
    echo "  - View logs:    npm run worker:logs"
    echo "  - Stop worker:  npm run worker:stop"
    echo "  - Restart:      npm run worker:restart"
    echo "  - Status:       pm2 status"
    echo ""
}

# Run main function
main "$@"
