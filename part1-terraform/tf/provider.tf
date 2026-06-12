# (fixes: no tagging strategy — every resource inherits these)

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "techkraft-core"
      Environment = var.environment
      ManagedBy   = "terraform"
      Owner       = "platform-team"
      CostCenter  = "engineering"
    }
  }
}
