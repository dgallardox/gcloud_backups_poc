#!/bin/bash

gcloud --version >/dev/null 2>&1 || { echo >&2 "gcloud CLI is required but it's not installed. Aborting."; exit 1; }
gcloud config set project wpe-fluid-dev-us-central1-1 >/dev/null 2>&1 || { echo >&2 "Failed to set gcloud project to wpe-fluid-dev-us-central1-1. Aborting."; exit 1; }
printf "gcloud CLI is installed and project is set to wpe-fluid-dev-us-central1-1\n"