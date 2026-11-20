config {
  call_module_type = "local"
  force            = false
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}

# Modules deliberately take typed object inputs; documenting every nested attribute adds noise.
rule "terraform_documented_variables" {
  enabled = false
}

rule "terraform_naming_convention" {
  enabled = true
}
