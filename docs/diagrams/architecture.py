"""Architecture diagrams as code.

Regenerate:  pip install diagrams  (needs Graphviz)  &&  python docs/diagrams/architecture.py
Outputs:     docs/diagrams/architecture.png, docs/diagrams/pipeline.png
"""

from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.azure.identity import AppRegistrations
from diagrams.azure.compute import ContainerApps
from diagrams.azure.monitor import ApplicationInsights, LogAnalyticsWorkspaces
from diagrams.azure.security import KeyVaults
from diagrams.azure.storage import BlobStorage
from diagrams.custom import Custom
from diagrams.onprem.ci import GithubActions
from diagrams.onprem.client import User
from diagrams.onprem.iac import Terraform
from diagrams.onprem.vcs import Github

HERE = Path(__file__).parent
ICON = lambda name: str(HERE / "icons" / f"{name}.png")  # noqa: E731

GRAPH = {
    "fontname": "Helvetica",
    "fontsize": "22",
    "pad": "0.6",
    "nodesep": "0.55",
    "ranksep": "0.9",
    "splines": "spline",
    "bgcolor": "white",
}
NODE = {"fontname": "Helvetica", "fontsize": "12"}
EDGE = {"fontname": "Helvetica", "fontsize": "11", "color": "#555555"}


def cluster(label, color, bg):
    return {
        "fontname": "Helvetica-Bold",
        "fontsize": "14",
        "labeljust": "l",
        "style": "rounded,filled",
        "color": color,
        "fillcolor": bg,
        "penwidth": "1.6",
    }


CLAUDE = ("#D97757", "#FBF1EC")
AZURE = ("#0078D4", "#EEF6FC")
GH = ("#24292F", "#F6F8FA")
OIDC = Edge(color="#2DA44E", style="dashed", label="OIDC, no secrets")


with Diagram(
    "Claude Platform as code",
    filename=str(HERE / "architecture"),
    outformat="png",
    show=False,
    direction="LR",
    graph_attr=GRAPH,
    node_attr=NODE,
    edge_attr=EDGE,
):
    dev = User("Engineer\n(PR + approval)")

    with Cluster("GitHub  ·  hkaanturgut/claude-platform-as-code", graph_attr=cluster("", *GH)):
        repo = Github("main\n(protected)")
        with Cluster("GitHub Actions", graph_attr=cluster("", "#57606A", "#FFFFFF")):
            ci = GithubActions("ci.yml\nfmt · validate")
            org_wf = GithubActions("org.yml\nenv: org-admin")
            agents_wf = GithubActions("agents.yml\nplan → production")
            obs_wf = GithubActions("observability.yml\nplan → production")
        tf = Terraform("Terraform 1.12\nanthropics/anthropic\nv0.1.0")

    with Cluster("Azure  ·  rg-claude-platform-tfstate", graph_attr=cluster("", *AZURE)):
        entra = AppRegistrations("Entra app\nfederated creds\n(plan/production/org-admin)")
        state = BlobStorage("tfstate\nZRS · versioned\nEntra-only")

    with Cluster("Claude Platform  ·  organization", graph_attr=cluster("", *CLAUDE)):
        with Cluster("Organization level (01-org)", graph_attr=cluster("", CLAUDE[0], "#FFFFFF")):
            fed = Custom("Workload identity\nissuer + 2 rules", ICON("federation"))
            sa = Custom("Service accounts\nagents-lab-ci\nagents-lab-org-ci", ICON("service-account"))
            ws = Custom("Workspace\nagents-lab", ICON("workspace"))

        with Cluster("Workspace agents-lab (02-agents)", graph_attr=cluster("", CLAUDE[0], "#FFFFFF")):
            agent = Custom("Agent\niac-reviewer", ICON("claude"))
            skill = Custom("Skill\ntf-plan-risk", ICON("skill"))
            memory = Custom("Memory store\niac-playbook", ICON("memory"))
            env = Custom("Environment\nlocked-down egress", ICON("environment"))
            vault = Custom("Vault\nwrite-only creds", ICON("vault"))
            deploy = Custom("Deployment\nweekly · $0.50 cap", ICON("deployment"))

    with Cluster("MCP servers", graph_attr=cluster("", "#6E7781", "#FFFFFF")):
        learn = Custom("Microsoft Learn\nMCP", ICON("mcp"))
        ghmcp = Github("GitHub MCP\n(optional)")
        learn - Edge(style="invis") - ghmcp

    with Cluster("Azure  ·  rg-claude-platform-observability (03-observability)", graph_attr=cluster("", *AZURE)):
        collector = ContainerApps("otel-collector\nOTLP/HTTP + bearer")
        receiver = ContainerApps("webhook-receiver\nStandard Webhooks")
        kv = KeyVaults("Key Vault\nwrite-only secrets")
        appi = ApplicationInsights("App Insights")
        law = LogAnalyticsWorkspaces("Log Analytics")

    repo >> obs_wf >> tf

    dev >> Edge(label="PR / merge") >> repo >> [ci, org_wf, agents_wf]
    [org_wf, agents_wf] >> tf
    tf >> OIDC >> entra >> Edge(label="state lock + read/write") >> state
    tf >> Edge(color="#D97757", style="dashed", label="OIDC → federation rule") >> fed
    fed >> sa
    tf >> Edge(color="#D97757", label="01-org") >> ws
    tf >> Edge(color="#D97757", label="02-agents") >> deploy

    deploy >> Edge(label="runs") >> agent
    agent >> skill
    agent >> Edge(label="read/write") >> memory
    deploy >> Edge(label="sandbox") >> env
    deploy >> Edge(label="credentials") >> vault
    agent >> Edge(color="#7A3E9D", label="session traces") >> collector
    deploy >> Edge(color="#7A3E9D", style="dashed", label="webhooks") >> receiver
    collector >> appi >> law
    receiver >> Edge(label="stdout") >> law
    kv >> Edge(style="dotted", label="KV refs (managed identity)") >> [collector, receiver]

    agent >> Edge(style="dotted", label="MCP tools") >> learn
    agent >> Edge(style="dotted", label="token from vault") >> ghmcp


with Diagram(
    "Enterprise delivery flow",
    filename=str(HERE / "pipeline"),
    outformat="png",
    show=False,
    direction="LR",
    graph_attr={**GRAPH, "ranksep": "0.7"},
    node_attr=NODE,
    edge_attr=EDGE,
):
    eng = User("Engineer")
    pr = Github("Pull request")
    validate = GithubActions("ci.yml\nfmt + validate\n(no credentials)")
    merge = Github("merge → main")

    with Cluster("agents.yml  (workspace credential)", graph_attr=cluster("", *CLAUDE)):
        a_plan = GithubActions("plan\nenv: plan\nworkspace:developer")
        a_gate = User("approve\nenv: production")
        a_apply = GithubActions("apply\nre-plan + apply\nsame job")

    with Cluster("org.yml  (org:admin, Console-created rule)", graph_attr=cluster("", "#8250DF", "#F6F1FF")):
        o_gate = User("approve\nenv: org-admin")
        o_apply = GithubActions("plan + apply\n10-min token")

    claude = Custom("Claude Platform", ICON("anthropic"))
    state = BlobStorage("Azure Blob\nstate")

    eng >> pr >> validate >> merge
    merge >> Edge(label="02-agents/** changed") >> a_plan >> a_gate >> a_apply
    merge >> Edge(label="01-org/** changed") >> o_gate >> o_apply
    [a_apply, o_apply] >> Edge(color="#D97757") >> claude
    [a_plan, a_apply, o_apply] >> Edge(style="dashed", color="#0078D4") >> state
