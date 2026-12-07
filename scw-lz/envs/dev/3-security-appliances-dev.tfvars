# ===========================================================================
# Stage 3 - Security Appliances: live terraform.tfvars
# Committed template with placeholder values; copy to the gitignored
# 3-security-appliances-<env>-demo.tfvars with real values. Zones / CIDRs /
# management CIDRs live in the stage data YAML, not here.
# ===========================================================================

common_tags     = {}            # e.g. common_tags = { compliance = "pci-dss", data-classification = "internal" }
organization_id = "YOUR_ORG_ID" # Scaleway Organization ID
project_key     = "dev"         # bootstrap project hosting the firewalls
region          = "fr-par"
zone            = "fr-par-2"

# Same per-user prefix as the bootstrap stage; drives only the image-import
# bucket name (<prefix>-<env>-image-import-<timestamp>).
state_bucket_prefix = "lz-myorg"

# ---------------------------------------------------------------------------
# OPNsense secrets - never commit real values.
# Generate the bcrypt hash for a chosen root password with:
#   htpasswd -bnBC 12 "" '<password>' | tr -d ':\n'
# ---------------------------------------------------------------------------
opnsense_root_password      = "lzscalewayfw"
opnsense_root_password_hash = "$2y$12$IbRoma62wZ4Yth7j0NqP/e2ZMjiG5XA.89C0GlmY6BRmEN0muS9NC"
carp_password               = "iIyZnhy9cQyBlHlrToKIFnlB"

# SSH keys are AUTOMATED - no hand-pasted values here:
# root/admin key derives from stage-0's admin key; backup exporter key from
# scw-lz/keys-dev/fw-backup/id_ed25519.pub. Omit the *_ssh_public_key vars.
