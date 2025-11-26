#!/bin/bash

# Shared utility functions for backup scripts

# Setup cleanup trap for temporary Cloud SQL instances

setup_cleanup() {
    local instance_name="$1"

    if [[ -z "$instance_name" ]]; then
        echo "[ERROR] setup_cleanup requires an instance name parameter"
        return 1
    fi

    cleanup() {
        if gcloud sql instances describe "$instance_name" &>/dev/null; then
            echo "[WARNING] Cleaning up temporary instance due to error..."
            gcloud sql instances delete "$instance_name" --quiet
        fi
    }

    trap cleanup EXIT ERR INT TERM
}

# Disable cleanup trap after successful completion

teardown_cleanup() {
    trap - EXIT ERR INT TERM
}

# Create a temporary Cloud SQL instance

create_temp_instance() {
    local temp_instance="$1"
    local step_label="${2:-INFO}"

    if [[ -z "$temp_instance" ]]; then
        echo "[ERROR] create_temp_instance requires an instance name parameter"
        return 1
    fi

    echo "[$step_label] Creating temporary instance: $temp_instance"
    gcloud sql instances create "$temp_instance" \
        --database-version="MYSQL_8_4" \
        --tier="db-c4a-highmem-2" \
        --region="us-central1" \
        --network="projects/wpe-fluid-dev-us-central1-1/global/networks/fluid-vpc-network-us-central1" \
        --no-assign-ip \
        --availability-type=ZONAL \
        --storage-type=HYPERDISK_BALANCED \
        --storage-size=50 \
        --no-backup \
        --tags=type=temporary

    echo "[INFO] Temporary instance created successfully"
    echo ""
}

# Restore a backup to a specified instance

restore_backup_to_instance() {
    local backup_id="$1"
    local source_instance="$2"
    local temp_instance="$3"
    local log_prefix="${4:-[INFO]}"

    if [[ -z "$backup_id" ]] || [[ -z "$source_instance" ]] || [[ -z "$temp_instance" ]]; then
        echo "[ERROR] restore_backup_to_instance requires backup_id, source_instance, and temp_instance parameters"
        return 1
    fi

    echo "${log_prefix} Restoring backup $backup_id to $temp_instance"
    gcloud sql backups restore "$backup_id" \
        --backup-instance="$source_instance" \
        --restore-instance="$temp_instance" \
        --quiet

    echo "[INFO] Backup restored successfully"
    echo ""
}
