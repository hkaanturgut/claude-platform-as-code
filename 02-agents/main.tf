data "anthropic_models" "active" {
  model_lifecycle = ["active"]
}

locals {
  model_ids      = [for m in data.anthropic_models.active.items : m.id]
  learn_mcp_url  = "https://learn.microsoft.com/api/mcp"
  github_mcp_url = "https://api.githubcopilot.com/mcp/"
  use_github_mcp = var.github_mcp_token_version > 0
}

# --- Sandbox ----------------------------------------------------------------
# No package registries, no arbitrary hosts. MCP servers configured on the
# agent are the only way out.
resource "anthropic_beta_environment" "locked" {
  name                = "locked-down"
  description         = "Egress limited to the agent's MCP servers."
  deletion_protection = var.deletion_protection
  config = {
    cloud = {
      networking = {
        limited = {
          allow_package_managers = false
          allow_mcp_servers      = true
          allowed_hosts          = []
        }
      }
    }
  }
}

# --- Credentials ------------------------------------------------------------
resource "anthropic_beta_vault" "tools" {
  display_name        = "agents-lab tools"
  deletion_protection = var.deletion_protection
  metadata            = { managed_by = "terraform" }
}

# GitHub MCP token: write-only, never in state or plan. CI passes it from a
# GitHub secret; set github_mcp_token_version > 0 to create it, bump to rotate.
resource "anthropic_beta_vault_credential" "github" {
  count        = local.use_github_mcp ? 1 : 0
  vault_id     = anthropic_beta_vault.tools.id
  display_name = "github-mcp"
  auth = {
    static_bearer = {
      mcp_server_url   = local.github_mcp_url
      token_wo         = var.github_mcp_token
      token_wo_version = var.github_mcp_token_version
    }
  }
}

# --- Skill ------------------------------------------------------------------
resource "anthropic_skill" "plan_risk" {
  deletion_protection = var.deletion_protection

  dynamic "file" {
    for_each = fileset(path.module, "skills/tf-plan-risk/**")
    content {
      path   = trimprefix(file.value, "skills/")
      source = "${path.module}/${file.value}"
    }
  }
}

# --- Memory -----------------------------------------------------------------
resource "anthropic_beta_memory_store" "playbook" {
  name                = "iac-playbook"
  description         = "Repo conventions and lessons learned. Read before reviewing; append new lessons."
  deletion_protection = var.deletion_protection
}

resource "anthropic_beta_memory" "seed" {
  for_each        = fileset("${path.module}/memories", "*.md")
  memory_store_id = anthropic_beta_memory_store.playbook.id
  path            = "/${each.value}"
  content         = file("${path.module}/memories/${each.value}")

  # The agent appends to these files at run time; Terraform only seeds them.
  lifecycle {
    ignore_changes = [content]
  }
}

# --- Agent ------------------------------------------------------------------
resource "anthropic_beta_agent" "reviewer" {
  name                = "iac-reviewer"
  description         = "Reviews Terraform changes for risk with the tf-plan-risk skill, Microsoft Learn and the iac-playbook memory."
  deletion_protection = var.deletion_protection
  model               = { id = var.model }
  system              = <<-EOT
    You review Terraform changes in the hkaanturgut/claude-platform-as-code repo.
    Use the tf-plan-risk skill for every review. Check Microsoft Learn for Azure
    facts instead of guessing. Read /mnt/memory/iac-playbook before you start and
    append any new lesson to lessons.md. Never approve anything yourself.
  EOT

  mcp_servers = concat(
    [{ url = { name = "microsoft-learn", url = local.learn_mcp_url } }],
    local.use_github_mcp ? [{ url = { name = "github", url = local.github_mcp_url } }] : [],
  )

  tools = concat(
    [
      {
        agent_toolset_20260401 = {
          default_config = { permission_policy = "always_allow" }
          configs = [
            { web_search = { enabled = false } },
            { web_fetch = { enabled = false } },
          ]
        }
      },
      {
        mcp_toolset = {
          mcp_server_name = "microsoft-learn"
          # MCP toolsets default to always_ask, which stalls an unattended
          # scheduled run. Learn is public, read-only documentation.
          default_config = { permission_policy = "always_allow" }
        }
      },
    ],
    local.use_github_mcp ? [
      {
        mcp_toolset = {
          mcp_server_name = "github"
          # Read-only by policy: anything not listed needs approval.
          default_config = { permission_policy = "always_ask" }
          configs = [
            { name = "get_file_contents", permission_policy = "always_allow" },
            { name = "list_commits", permission_policy = "always_allow" },
            { name = "search_code", permission_policy = "always_allow" },
            { name = "pull_request_read", permission_policy = "always_allow" },
          ]
        }
      }
    ] : [],
  )

  skills = [
    { custom = { skill_id = anthropic_skill.plan_risk.id } },
  ]

  metadata = { managed_by = "terraform", webhook_test = "2026-12-08" }

  lifecycle {
    precondition {
      condition     = contains(local.model_ids, var.model)
      error_message = "Model ${var.model} is not an active model in this workspace."
    }
  }
}

# --- Scheduled run ----------------------------------------------------------
# Each run starts a session that costs API credits, capped by `budget`.
resource "anthropic_beta_deployment" "weekly_review" {
  count          = var.enable_schedule ? 1 : 0
  name           = "weekly-iac-review"
  description    = "Weekly risk review of the latest Terraform changes."
  environment_id = anthropic_beta_environment.locked.id

  agent = {
    agent = {
      id      = anthropic_beta_agent.reviewer.id
      version = anthropic_beta_agent.reviewer.version
    }
  }

  schedule = {
    cron = {
      expression = var.schedule_cron
      timezone   = "America/Toronto"
    }
  }

  budget = {
    limit = {
      max_list_cost = { amount = var.run_budget_cents, currency = "USD" }
    }
  }

  vault_ids = [anthropic_beta_vault.tools.id]

  resources = [
    {
      memory_store = {
        memory_store_id = anthropic_beta_memory_store.playbook.id
        access          = "read_write"
        instructions    = "Repo conventions and lessons. Read first; append new lessons to lessons.md."
      }
    },
  ]

  initial_events = [
    {
      user_message = {
        content = [
          { text = { text = "Review the Terraform changes merged to main in hkaanturgut/claude-platform-as-code during the last 7 days. Produce the tf-plan-risk table and record any new lesson in memory." } }
        ]
      }
    }
  ]
}
