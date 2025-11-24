#!/bin/bash
set -e

function list_databases() {
    INSTANCE_NAME=${1:-csi-standard-backups-poc}

    echo "Listing databases for instance: $INSTANCE_NAME"
    echo ""

    gcloud sql databases list --instance="$INSTANCE_NAME"
}

list_databases "$1"
