#!/bin/bash
set -e

function restore_database() {
    DB_NAME=${1}
    FILENAME=${2}
    INSTANCE_NAME=${3:-csi-standard-backups-poc}
    BUCKET=${4:-gs://csi-backups-poc}

    if [[ -z "$DB_NAME" ]]; then
        echo "Missing database name argument."
        exit 1
    fi
    
    if [[ -z "$FILENAME" ]]; then
        echo "Missing filename argument."
        exit 1
    fi

    FULL_URI="${BUCKET}/${FILENAME}"

    gcloud sql import sql "$INSTANCE_NAME" "$FULL_URI" --database="$DB_NAME"
}

restore_database "$1" "$2" "$3" "$4"
