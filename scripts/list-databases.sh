#!/bin/bash
set -e

# list all databases for a GCloud SQL instance
# see docs at cloud.google.com/sdk/gcloud/reference/sql/databases/list

function list_databases() {
    INSTANCE_NAME=${1:-csi-standard-backups-poc}

    echo "Listing databases for instance: $INSTANCE_NAME"
    gcloud sql databases list --instance="$INSTANCE_NAME"
}

list_databases "$1"
