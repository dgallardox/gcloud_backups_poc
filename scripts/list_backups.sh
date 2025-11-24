#!/bin/bash
set -e

function list_backup() {
    INSTANCE_NAME=${1:-csi-standard-backups-poc}

    echo "Listing backups for instance: $INSTANCE_NAME"

    gcloud sql backups list --instance="$INSTANCE_NAME"
}

list_backup "$1"