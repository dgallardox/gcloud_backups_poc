#!/bin/bash
set -e

function export_database() {
    DB_NAME=${1}
    INSTANCE_NAME=${2:-csi-standard-backups-poc}
    BUCKET=${3:-gs://csi-backups-poc}

    if [[ -z "$DB_NAME" ]]; then
        echo "Missing database name argument."
        exit 1
    fi

    TIMESTAMP=$(date +"%Y%m%d-%H%M%S")
    FILENAME="backup-${INSTANCE_NAME}-${DB_NAME}-${TIMESTAMP}.sql"
    FULL_URI="${BUCKET}/${FILENAME}"

    gcloud sql export sql "$INSTANCE_NAME" "$FULL_URI" --database="$DB_NAME"
}

export_database "$1" "$2" "$3"
