"""AWS architecture diagram with the official AWS architecture icons.

Regenerate (needs Graphviz on PATH and `pip install diagrams`), from the repo root:
    python docs/diagrams/aws_architecture.py            # dark, used in the README
    python docs/diagrams/aws_architecture.py --light    # light, for slides or print
Writes docs/diagrams/aws-architecture.png (dark) or aws-architecture-light.png.
"""
import sys
from pathlib import Path

import diagrams
from diagrams import Cluster, Diagram, Edge
from diagrams.aws.compute import EC2ContainerRegistry, Fargate
from diagrams.aws.database import Dynamodb, ElasticacheForRedis
from diagrams.aws.general import Users
from diagrams.aws.management import Cloudwatch
from diagrams.aws.network import ElbApplicationLoadBalancer, Route53
from diagrams.custom import Custom

HERE = Path(__file__).parent
LIGHT = "--light" in sys.argv

THEMES = {
    "dark": {
        "out": HERE / "aws-architecture",
        "bg": "#000000", "text": "#E8EAED", "muted": "#AEB4BA", "edge": "#8A9299",
        "primary_fill": "#0B1620", "primary": "#2E8BD0",
        "secondary_fill": "#1E1409", "secondary": "#E07B2E",
        "vpc_fill": "transparent", "vpc": "#9D6BFF",
        "cache": "#F0525C", "data": "#5C6BF0", "side": "#8A9299",
    },
    "light": {
        "out": HERE / "aws-architecture-light",
        "bg": "#FFFFFF", "text": "#232F3E", "muted": "#545B64", "edge": "#545B64",
        "primary_fill": "#EEF6FF", "primary": "#147EBA",
        "secondary_fill": "#FFF5EB", "secondary": "#D86613",
        "vpc_fill": "#FFFFFF", "vpc": "#8C4FFF",
        "cache": "#C7131F", "data": "#3B48CC", "side": "#879196",
    },
}
T = THEMES["light" if LIGHT else "dark"]
FONT = "Helvetica"

graph = {"fontname": FONT, "fontsize": "24", "fontcolor": T["text"], "bgcolor": T["bg"],
         "pad": "0.5", "nodesep": "0.9", "ranksep": "0.9", "splines": "spline",
         "labelloc": "t", "newrank": "true"}
node = {"fontname": FONT, "fontsize": "13", "fontcolor": T["text"]}
edge = {"fontname": FONT, "fontsize": "12", "fontcolor": T["muted"], "color": T["edge"]}

region_base = {"fontname": f"{FONT}-Bold", "fontsize": "16", "margin": "24", "penwidth": "2",
               "labeljust": "r"}
PRIMARY = {**region_base, "bgcolor": T["primary_fill"], "pencolor": T["primary"],
           "fontcolor": T["primary"]}
SECONDARY = {**region_base, "bgcolor": T["secondary_fill"], "pencolor": T["secondary"],
             "fontcolor": T["secondary"]}
VPC = {"fontname": FONT, "fontsize": "13", "bgcolor": T["vpc_fill"], "pencolor": T["vpc"],
       "style": "dashed", "margin": "26", "fontcolor": T["vpc"], "labelloc": "b",
       "labeljust": "l"}


def E(**kw) -> Edge:
    """Edge with a theme-coloured label; diagrams.Edge otherwise forces a dark label colour."""
    return Edge(fontcolor=T["muted"], **kw)


def clients_node(label: str):
    """The AWS Users icon is dark navy; on a dark background use a white copy of it."""
    if LIGHT:
        return Users(label)
    from PIL import Image

    icon = HERE / "icons" / "users-white.png"
    if not icon.exists():
        src = Path(diagrams.__file__).parent.parent / "resources" / "aws" / "general" / "users.png"
        img = Image.open(src).convert("RGBA")
        alpha = img.getchannel("A")
        white = Image.new("RGBA", img.size, (255, 255, 255, 255))
        white.putalpha(alpha)
        icon.parent.mkdir(exist_ok=True)
        white.save(icon)
    return Custom(label, str(icon))


def region(label: str, style: dict, writer: bool):
    with Cluster(label, graph_attr=style):
        ecr = EC2ContainerRegistry("ECR\napp image")
        with Cluster("VPC", graph_attr=VPC):
            alb = ElbApplicationLoadBalancer("Application\nLoad Balancer")
            app = Fargate("ECS Fargate\nSpring Boot")
            redis = ElasticacheForRedis("ElastiCache Redis\nread cache · TTL 30 s")
        table = Dynamodb("DynamoDB\nfeature-flags" + ("" if writer else " (replica)"))
        logs = Cloudwatch("CloudWatch\nlogs · metrics")

        alb >> app
        ecr >> E(style="dotted", color=T["side"], label="pull") >> app
        app >> E(color=T["cache"], label="1  cache\n(fail-open)") >> redis
        access = "2  miss → read\n    writes ✓" if writer else "2  miss → read\n    writes → 409"
        app >> E(color=T["data"], label=access) >> table
        app >> E(style="dotted", color=T["side"]) >> logs
        # keep DynamoDB on its own bottom row so the cross-region link is a straight line
        redis >> E(style="invis") >> table
    return alb, table


with Diagram("feature-flag-multiregion  ·  active-passive on AWS", filename=str(T["out"]),
             outformat="png", direction="TB", show=False,
             graph_attr=graph, node_attr=node, edge_attr=edge):
    clients = clients_node("Clients\nevaluate flags · admin writes")
    dns = Route53("Route 53 · failover CNAME, TTL 30 s\nhealth checks every 10 s")
    clients >> dns

    alb_p, ddb_p = region("us-east-1  ·  PRIMARY  ·  the only writer", PRIMARY, writer=True)
    alb_s, ddb_s = region("us-west-2  ·  SECONDARY  ·  read-only", SECONDARY, writer=False)

    dns >> E(label="  PRIMARY (healthy)", color=T["primary"], penwidth="2.5",
                tailport="s") >> alb_p
    dns >> E(label="  SECONDARY on failure\n  failover measured 58 s", color=T["secondary"],
                style="dashed", penwidth="2.5", tailport="s") >> alb_s

    # One-way on purpose: only us-east-1 accepts writes, so data only flows to the replica.
    ddb_p >> E(label="DynamoDB Global Tables replication\n~0.5 s avg · 1.2 s max",
                  color=T["data"], penwidth="3", constraint="false") >> ddb_s
