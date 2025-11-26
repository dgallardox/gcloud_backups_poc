#!/bin/bash
set -e

# describe a specific backup instance
# see docs at cloud.google.com/sdk/gcloud/reference/sql/backups/describe

function describe_backup() {
    BACKUP_ID=${1}
    INSTANCE_NAME=${2:-csi-standard-backups-poc}

    if [[ -z "$BACKUP_ID" ]]; then
        echo "Missing backup ID argument."
        exit 1
    fi

    gcloud sql backups describe "$BACKUP_ID" --instance="$INSTANCE_NAME"
}

describe_backup "$1" "$2"