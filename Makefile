.PHONY: setup list-backups list-db create-backup describe-backup export-backup restore-backup

setup:
	./scripts/setup.sh

list-backups: 
	./scripts/list_backups.sh

list-db:
	./scripts/list_databases.sh

create-backup:
	./scripts/create_backup.sh

describe-backup:
	./scripts/describe_backup.sh

export-backup:
	./scripts/export_backup.sh

restore-backup:
	./scripts/restore_backup.sh