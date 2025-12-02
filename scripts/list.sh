#!/bin/bash
set -e

# list all backups for a GCloud SQL instance
# see docs at cloud.google.com/sdk/gcloud/reference/sql/backups/list

function list_backup() {
    INSTANCE_NAME=${1:-csi-standard-backups-poc}

    echo "Listing backups for instance: $INSTANCE_NAME"
    gcloud sql backups list --instance="$INSTANCE_NAME"
}

list_backup "$1"