#!/bin/bash
set -e

function list_db_backups() {
    DB_NAME=${1}
    INSTANCE_NAME=${2:-csi-standard-backups-poc}
    BUCKET=${3:-gs://csi-backups-poc}

    if [[ -z "$DB_NAME" ]]; then
        echo "Missing database name argument."
        exit 1
    fi

    SEARCH_PATTERN="${BUCKET}/backup-${INSTANCE_NAME}-*${DB_NAME}*.sql"
    
    gcloud storage ls "$SEARCH_PATTERN"
}

list_db_backups "$1" "$2" "$3"
