#!/bin/bash
set -e

# manually initiate a backup for a GCloud SQL instance
# see docs at cloud.google.com/sdk/gcloud/reference/sql/backups/create

function create_backup() {
    INSTANCE_NAME=${1:-csi-standard-backups-poc}

    # interactively prompt for optional description
    read -p "Enter backup description (press Enter to skip): " DESCRIPTION
    echo ""

    if [[ -z "$DESCRIPTION" ]]; then
        gcloud sql backups create --instance="$INSTANCE_NAME"
    else
        gcloud sql backups create --instance="$INSTANCE_NAME" --description="$DESCRIPTION"
    fi
}

create_backup "$1"