# ---------------------------------------------------------------------------
# Scaleway Landing Zone Toolkit
#
# Terraform multi-stage landing zone: `bootstrap` first, then stages 1-6, all
# driven by scripts/apply.sh and scripts/destroy.sh (shared lib: stages.sh).
#
#   make help           full target reference (ENV/STAGE semantics live there)
#   make init && make validate   local quality gate before touching the cloud
#   make plan && make apply      dry-run / deploy (STAGE=n for one stage)
#
# Env airflow: ENV (default dev); cloud targets need ORG_ID + SCW key - the
# bootstrap writes one deploy key per project and stages load it themselves,
# so no manual key juggling for normal use. See README.md and docs/.
# ---------------------------------------------------------------------------

.PHONY: help init fmt validate plan apply bootstrap apply-existing destroy \
        destroy-keep-bootstrap delete-s3 fw-test-env fw-test sample-kapsule \
        delete-vpn-secrets clean test

# ---------------------------------------------------------------------------
# Quality & hygiene (no cloud) - safe to run before anything else
# ---------------------------------------------------------------------------

# Install providers/modules in every terraform dir. FORCE=1 re-inits -upgrade.
init:
	@terraform version >/dev/null 2>&1 || { echo "error: terraform not on PATH"; exit 1; }
	@missing=0; \
	for d in scw-lz/bootstrap scw-lz/stages/*/ samples/*/; do \
		[ -d "$${d}" ] || continue; \
		[ -n "$$(ls "$${d}"/*.tf 2>/dev/null | head -1)" ] || { echo "init: skipping $${d} (no .tf files)"; continue; }; \
		if [ -d "$${d}/.terraform" ] && [ -z "$${FORCE:-}" ]; then \
			echo "init: skipping $${d} (already initialized - FORCE=1 to re-init)"; \
		else \
			extra=""; [ -n "$${FORCE:-}" ] && extra=" -upgrade"; \
			echo "init: $${d}"; \
			(cd "$${d}" && terraform init -input=false -backend=false$${extra}) || { echo "init FAILED: $${d}"; missing=1; }; \
		fi; \
	done; \
	[ "$${missing}" -eq 0 ] || exit 1

# Format every terraform source file (modules + bootstrap + stages + samples).
fmt:
	terraform fmt -recursive modules/ scw-lz/bootstrap scw-lz/stages samples/

# Quality gate: fmt-check + validate + lint + hygiene + offline tests.
validate:
	./scripts/validate.sh

# Offline regression suite (no cloud, no network).
test:
	./tests/run-tests.sh

# Remove local .terraform dirs + python caches (re-run `make init` after).
clean:
	rm -rf scw-lz/*/.terraform scw-lz/stages/*/.terraform samples/*/.terraform
	rm -f scw-lz/.terraform.lock.hcl scw-lz/stages/*/.terraform.lock.hcl samples/*/.terraform.lock.hcl
	rm -rf scripts/__pycache__

# ---------------------------------------------------------------------------
# Cloud lifecycle - bootstrap once per env, then plan / apply / destroy
# ---------------------------------------------------------------------------

# Day-0 seed: org setup (projects, IAM, SSH, KMS, audit, secrets) + the state
# bucket + both per-project credential files. Run once per env, before stages.
bootstrap:
	./scripts/apply.sh $(or $(ENV),dev) --stage bootstrap

# Dry-run only: show what terraform would change, change nothing.
plan:
	./scripts/apply.sh $(or $(ENV),dev) $(if $(STAGE),--stage $(STAGE),)

# Deploy: bootstrap first, then all stages in order (STAGE=n deploys one).
apply:
	./scripts/apply.sh $(or $(ENV),dev) $(if $(STAGE),--stage $(STAGE),)

# Apply with bootstrap skipped (already bootstrapped).
apply-existing:
	./scripts/apply.sh $(or $(ENV),dev) --skip-bootstrap

# Tear down workload stages (2-6, reverse order). STAGE=n or STAGE=bootstrap
# destroys only that target; without STAGE the stage-1 baseline + bootstrap
# are kept. Destroy workloads first, the foundation last.
destroy:
	./scripts/destroy.sh $(or $(ENV),dev) $(if $(STAGE),--stage $(STAGE),)

# Teardown workload stages (2-6) + stage-1, keep the bootstrap foundation.
destroy-keep-bootstrap:
	./scripts/destroy.sh $(or $(ENV),dev) --everything --skip-bootstrap

# ---------------------------------------------------------------------------
# Operational helpers
# ---------------------------------------------------------------------------

# Regenerate scw-lz/envs/<env>/test-firewalls.env from live stage-3 state
# (run after a rebuild so IPs/VIPs are fresh).
fw-test-env:
	./scripts/gen_fw_battery_env.sh $(or $(ENV),dev)

# Run the firewall test battery. ARGS passes through, e.g. ARGS="--ensure".
fw-test:
	ENV="$(or $(ENV),dev)" ./scw-lz/stages/3-security-appliances/providers/opnsense/test-firewalls.sh $(ARGS)

# Purge leftover managed-S2S-VPN PSK secrets that survive a destroy.
delete-vpn-secrets:
	./scripts/delete_vpn_secrets.sh $(or $(ENV),dev) $(ARGS)

# Empty (objects + versions) then delete a leftover bucket.
#   make delete-s3 BUCKET=lz-dev-image-import -y
#   make delete-s3 BUCKET=lz-dev-terraform-state ARGS="--creds lz-dev-infra-ops -y"
delete-s3:
	./scripts/delete_s3.sh "$(BUCKET)" $(or $(ENV),dev) $(ARGS)

# kapsule-cluster sample (samples/k8s-cluster, standalone LOCAL state).
# Loads the per-env lz deploy key itself - no cd needed.
#   make sample-kapsule                   apply (default)
#   make sample-kapsule ACTION=plan       dry-run (no changes)
#   make sample-kapsule ACTION=destroy    tear down the pool
#   make sample-kapsule ENV=prod          another environment
sample-kapsule:
	./scripts/sample-kapsule.sh $(or $(ENV),dev) $(or $(ACTION),apply)

help:
	@echo "Scaleway Landing Zone Toolkit"
	@echo ""
	@echo "FLOW (in order):"
	@echo "  make init                    install providers/modules (offline-safe)"
	@echo "  make fmt                     format all terraform source"
	@echo "  make validate                quality gate (fmt-check, validate, hygiene)"
	@echo "  make plan                    dry-run: show what would change"
	@echo "  make apply                   deploy all stages in order"
	@echo "  make destroy                 tear down workload stages (2-6)"
	@echo ""
	@echo "TEAR DOWN ORDER (workloads first, foundation last):"
	@echo "  make destroy                   workload stages (2-6), keep stage-1 + bootstrap"
	@echo "  make destroy-keep-bootstrap    + stage-1, keep bootstrap foundation"
	@echo "  make destroy STAGE=bootstrap   foundation only (loads .creds/lz-creds.env)"
	@echo ""
	@echo "STAGE AS A FLAG (apply/plan/destroy):"
	@echo "  STAGE accepts the key (3-security-appliances) | number (3) | alias (stage-3)"
	@echo "  make apply    STAGE=3          deploy only stage 3"
	@echo "  make destroy  STAGE=bootstrap  destroy only the foundation"
	@echo ""
	@echo "BOOTSTRAP:"
	@echo "  make bootstrap                day-0 seed (org setup + state bucket + per-project keys)"
	@echo "  make apply-existing           apply skipping bootstrap (already done)"
	@echo ""
	@echo "SAMPLES / VERIFY / CLEANUP:"
	@echo "  make sample-kapsule           apply the kapsule-cluster pool (local state)"
	@echo "  make sample-kapsule ACTION=plan | ACTION=destroy"
	@echo "  make fw-test                  firewall test battery (ARGS passes through)"
	@echo "  make fw-test-env              regenerate test-firewalls.env from stage-3 state"
	@echo "  make delete-s3 BUCKET=<name>  empty + delete a leftover bucket"
	@echo "  make delete-vpn-secrets       purge leftover S2S-VPN PSK secrets"
	@echo "  make test                     offline regression suite"
	@echo "  make clean                    remove local .terraform dirs (re-init after)"
	@echo ""
	@echo "ENV (default dev), ORG_ID + SCW key required for cloud targets."
	@echo "Bootstrap writes one key per project; stages load it automatically."
