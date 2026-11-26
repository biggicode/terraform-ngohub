# Plans the configuration with mocked providers (no AWS access, no state) and checks what the
# NGO Hub own-login switch (ngohub_own_auth_enabled, T1) does. Run (terraform >= 1.11, e.g. in Docker):
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  override_during = plan

  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:eu-west-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"
      domain_validation_options = [
        { domain_name = "ngohub.test", resource_record_name = "_a.ngohub.test", resource_record_type = "CNAME", resource_record_value = "_a.acm" },
      ]
    }
  }
  mock_resource "aws_sesv2_email_identity" {
    defaults = {
      arn                     = "arn:aws:ses:eu-west-1:123456789012:identity/ngohub.test"
      dkim_signing_attributes = [{ tokens = ["t1", "t2", "t3"] }]
    }
  }

  mock_data "aws_availability_zones" {
    defaults = { names = ["eu-west-1a", "eu-west-1b", "eu-west-1c"], zone_ids = ["euw1-az1", "euw1-az2", "euw1-az3"] }
  }
  mock_data "aws_ecr_repository" {
    defaults = { repository_url = "123456789012.dkr.ecr.eu-west-1.amazonaws.com/repo" }
  }
  mock_resource "aws_sesv2_configuration_set" {
    defaults = { arn = "arn:aws:ses:eu-west-1:123456789012:configuration-set/main" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_region" {
    defaults = { name = "eu-west-1", region = "eu-west-1" }
  }
}

mock_provider "aws" {
  alias           = "acm"
  override_during = plan
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:eu-west-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"
      domain_validation_options = [
        { domain_name = "ngohub.test", resource_record_name = "_a.ngohub.test", resource_record_type = "CNAME", resource_record_value = "_a.acm" },
      ]
    }
  }
}

mock_provider "archive" {
  override_during = plan
}

override_resource {
  target          = aws_sesv2_email_identity.main
  override_during = plan
  values = {
    arn                     = "arn:aws:ses:eu-west-1:123456789012:identity/ngohub.test"
    email_identity          = "ngohub.test"
    dkim_signing_attributes = [{ tokens = ["t1", "t2", "t3"] }]
  }
}

override_data {
  target          = data.aws_iam_policy_document.ngohub_s3_private_policy
  override_during = plan
  values          = { json = "{}" }
}

override_data {
  target          = data.aws_iam_policy_document.ngohub_s3_public_policy
  override_during = plan
  values          = { json = "{}" }
}

override_data {
  target          = data.aws_iam_policy_document.vic_s3_private_policy
  override_during = plan
  values          = { json = "{}" }
}

override_data {
  target          = data.aws_iam_policy_document.vic_s3_public_policy
  override_during = plan
  values          = { json = "{}" }
}

variables {
  environment                          = "production"
  root_domain                          = "ngohub.test"
  bastion_public_key                   = "ssh-ed25519 AAAA test"
  ngohub_hmac_api_key                  = "x"
  ngohub_hmac_secret_key               = "x"
  ngohub_hmac_encryption_key           = "x"
  github_access_token                  = "x"
  expo_push_notifications_access_token = "x"
  vic_jwt_private_key                  = "x"
  vic_jwt_public_key                   = "x"
  vic_jwt_key_id                       = "x"
  vic_auth_token_key                   = "x"
  vic_google_client_ids                = "x"
  vic_google_web_client_id             = "x"
  vic_apple_services_id                = "x"
  vic_apple_team_id                    = "x"
  vic_apple_key_id                     = "x"
  vic_apple_private_key                = "x"

  # The switch on with every key: production must still ignore it.
  ngohub_own_auth_enabled = true
  ngohub_jwt_private_key  = "k"
  ngohub_jwt_public_key   = "k"
  ngohub_jwt_key_id       = "k"
  ngohub_auth_token_key   = "k"
  ngohub_oidc_jwks        = "k"
  ngohub_oidc_cookie_keys = "k"
}

run "production_ignores_the_switch" {
  command = plan

  plan_options {
    # Only what the switch touches: SES DKIM, ACM validation and S3 policies cannot be planned on mocks.
    target = [aws_secretsmanager_secret_version.ngohub_auth, module.ngohub_frontend, module.ngohub_backend]
  }

  assert {
    condition     = !local.ngohub_own_auth && length(aws_secretsmanager_secret.ngohub_auth) == 0
    error_message = "the switch took effect in production"
  }
  assert {
    condition     = local.ngohub_own_auth_environment == [] && local.ngohub_own_auth_secrets == []
    error_message = "no own-auth settings in production"
  }
  assert {
    condition     = local.ngohub.backend.image.tag == "2.0.3"
    error_message = "production keeps the pinned NGO Hub image"
  }
}

run "staging_with_the_switch_off_is_unchanged" {
  command = plan

  plan_options {
    target = [aws_secretsmanager_secret_version.ngohub_auth, module.ngohub_frontend, module.ngohub_backend]
  }

  variables {
    environment             = "staging"
    ngohub_own_auth_enabled = false
  }

  assert {
    condition     = length(aws_secretsmanager_secret.ngohub_auth) == 0
    error_message = "an NGO Hub auth secret with the switch off"
  }
  assert {
    condition     = local.ngohub_own_auth_environment == [] && local.ngohub_own_auth_secrets == []
    error_message = "settings added with the switch off"
  }
}

run "staging_own_auth" {
  command = plan

  plan_options {
    target = [aws_secretsmanager_secret_version.ngohub_auth, module.ngohub_frontend, module.ngohub_backend]
  }

  variables {
    environment = "staging"
  }

  assert {
    condition     = length(aws_secretsmanager_secret.ngohub_auth) == 1 && length(local.ngohub_own_auth_secrets) == 5
    error_message = "the NGO Hub auth secret and its five keys"
  }
  assert {
    condition     = [for e in local.ngohub_own_auth_environment : e.value if e.name == "OIDC_ISSUER"][0] == "https://id-staging.ngohub.test"
    error_message = "the issuer is id-staging.<root>"
  }
  assert {
    condition     = [for e in local.ngohub_own_auth_environment : e.value if e.name == "OIDC_INTERACTION_URL"][0] == "https://app-staging.ngohub.test/interaction"
    error_message = "the interaction page is on the staging SPA"
  }
}

run "staging_own_auth_refuses_missing_keys" {
  command = plan

  plan_options {
    target = [aws_secretsmanager_secret_version.ngohub_auth, module.ngohub_frontend, module.ngohub_backend]
  }

  variables {
    environment             = "staging"
    ngohub_oidc_cookie_keys = ""
  }

  expect_failures = [aws_secretsmanager_secret_version.ngohub_auth]
}
