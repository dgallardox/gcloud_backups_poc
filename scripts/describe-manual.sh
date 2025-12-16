#!/bin/bash
set -e

function describe_db_backup() {
    FILENAME=${1}
    BUCKET=${2:-gs://csi-backups-poc}

    if [[ -z "$FILENAME" ]]; then
        echo "Missing filename argument."
        exit 1
    fi

    SEARCH_PATTERN="${BUCKET}/${FILENAME}"
    
    gcloud storage objects describe "$SEARCH_PATTERN"
}

describe_db_backup "$1" "$2"
