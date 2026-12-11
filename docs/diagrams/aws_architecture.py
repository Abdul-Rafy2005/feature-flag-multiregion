"""AWS architecture diagram with the official AWS architecture icons.

Regenerate (needs Graphviz on PATH and `pip install diagrams`), from the repo root:
    python docs/diagrams/aws_architecture.py
Writes docs/diagrams/aws-architecture.png.
"""
from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.aws.compute import EC2ContainerRegistry, Fargate
from diagrams.aws.database import Dynamodb, ElasticacheForRedis
from diagrams.aws.general import Users
from diagrams.aws.management import Cloudwatch
from diagrams.aws.network import ElbApplicationLoadBalancer, Route53

OUT = Path(__file__).with_name("aws-architecture")

FONT = "Helvetica"
graph = {"fontname": FONT, "fontsize": "24", "pad": "0.5", "nodesep": "0.9", "ranksep": "0.9",
         "splines": "spline", "labelloc": "t", "newrank": "true"}
node = {"fontname": FONT, "fontsize": "13"}
edge = {"fontname": FONT, "fontsize": "12", "color": "#545B64"}

region_base = {"fontname": f"{FONT}-Bold", "fontsize": "16", "margin": "24", "penwidth": "2",
               "labeljust": "r"}
PRIMARY = {**region_base, "bgcolor": "#EEF6FF", "pencolor": "#147EBA", "fontcolor": "#147EBA"}
SECONDARY = {**region_base, "bgcolor": "#FFF5EB", "pencolor": "#D86613", "fontcolor": "#D86613"}
VPC = {"fontname": FONT, "fontsize": "13", "bgcolor": "#FFFFFF", "pencolor": "#8C4FFF",
       "style": "dashed", "margin": "26", "fontcolor": "#8C4FFF", "labelloc": "b", "labeljust": "l"}

CACHE = "#C7131F"   # ElastiCache red
DATA = "#3B48CC"    # DynamoDB blue
SIDE = "#879196"


def region(name: str, label: str, style: dict, writer: bool):
    with Cluster(label, graph_attr=style):
        ecr = EC2ContainerRegistry("ECR\napp image")
        with Cluster("VPC", graph_attr=VPC):
            alb = ElbApplicationLoadBalancer("Application\nLoad Balancer")
            app = Fargate("ECS Fargate\nSpring Boot")
            redis = ElasticacheForRedis("ElastiCache Redis\nread cache · TTL 30 s")
        table = Dynamodb("DynamoDB\nfeature-flags" + ("" if writer else " (replica)"))
        logs = Cloudwatch("CloudWatch\nlogs · metrics")

        alb >> app
        ecr >> Edge(style="dotted", color=SIDE, label="pull") >> app
        app >> Edge(color=CACHE, label="1  cache\n(fail-open)") >> redis
        access = "2  miss → read\n    writes ✓" if writer else "2  miss → read\n    writes → 409"
        app >> Edge(color=DATA, label=access) >> table
        app >> Edge(style="dotted", color=SIDE) >> logs
        # keep DynamoDB on its own bottom row so the cross-region link is a straight line
        redis >> Edge(style="invis") >> table
    return alb, table


with Diagram("feature-flag-multiregion  ·  active-passive on AWS", filename=str(OUT),
             outformat="png", direction="TB", show=False,
             graph_attr=graph, node_attr=node, edge_attr=edge):
    clients = Users("Clients\nevaluate flags · admin writes")
    dns = Route53("Route 53 · failover CNAME, TTL 30 s\nhealth checks every 10 s")
    clients >> dns

    alb_p, ddb_p = region("us-east-1", "us-east-1  ·  PRIMARY  ·  the only writer",
                          PRIMARY, writer=True)
    alb_s, ddb_s = region("us-west-2", "us-west-2  ·  SECONDARY  ·  read-only",
                          SECONDARY, writer=False)

    dns >> Edge(label="  PRIMARY (healthy)", color="#147EBA", penwidth="2.5",
                tailport="s") >> alb_p
    dns >> Edge(label="  SECONDARY on failure\n  failover measured 58 s", color="#D86613",
                style="dashed", penwidth="2.5", tailport="s") >> alb_s

    # One-way on purpose: only us-east-1 accepts writes, so data only flows to the replica.
    ddb_p >> Edge(label="DynamoDB Global Tables replication\n~0.5 s avg · 1.2 s max",
                  color=DATA, penwidth="3", constraint="false") >> ddb_s
