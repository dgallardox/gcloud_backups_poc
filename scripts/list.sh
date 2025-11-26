#!/bin/bash
set -e

function list_backup() {
    INSTANCE_NAME=${1:-csi-standard-backups-poc}
    
    gcloud sql backups list --instance="$INSTANCE_NAME"
}

list_backup "$1"