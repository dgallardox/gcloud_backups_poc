#!/bin/bash

gcloud --version >/dev/null 2>&1 || { echo >&2 "gcloud CLI is required but it's not installed...please install that. Aborting."; exit 1; }
printf "gcloud CLI is installed\n"
gcloud config set project wpe-fluid-dev-us-central1-1 >/dev/null 2>&1 || { echo >&2 "Failed to set gcloud project to wpe-fluid-dev-us-central1-1. Aborting."; exit 1; }
printf "gcloud project set to wpe-fluid-dev-us-central1-1\n"