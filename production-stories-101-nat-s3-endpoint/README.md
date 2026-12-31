# NAT Gateway vs S3 Gateway Endpoint Cost Demo

Companion calculator for **"A Free S3 Transfer Can Still Cost $90 a Month"**.

A hypothetical nightly report job reads 2,000 GB (2 TB, using 1,000 GB = 1 TB) from Amazon S3 each month. This calculator compares sending that traffic through a NAT gateway with sending it through an S3 gateway endpoint.

## Highlighted results

Prices are USD list prices for **us-east-1** and **ap-south-1**, checked on **31 December 2026**. These are arithmetic estimates, not a measured AWS bill.

| Monthly cost | us-east-1 | ap-south-1 |
|---|---:|---:|
| Wrong way: all 2,000 GB through NAT, plus NAT hourly fee | $122.85 | $152.88 |
| S3 through gateway endpoint, NAT kept for other traffic | **$32.85** | **$40.88** |
| **Monthly saving** | **$90.00** | **$112.00** |
| Saving over 12 identical months | $1,080.00 | $1,344.00 |
| Comparison: 10 GB/month processed by NAT | $0.45 | $0.56 |

- The NAT gateway remains in both cases. Deleting it saves its hourly fee too, but only do that if nothing else needs it.
- The calculator isolates the cost of the S3 downloads. Other internet traffic defaults to zero.

## Setup and how to run

Requires Python 3.9 or newer. Standard library only. No AWS account or credentials needed.

```bash
python3 nat_cost.py
```

Use your own traffic and region:

```bash
python3 nat_cost.py --region ap-south-1 --s3-gb 500 --other-gb 20 --nat-count 2
python3 nat_cost.py --help
```

- `--s3-gb`: monthly traffic to and from S3 in the same region.
- `--other-gb`: monthly traffic that still goes through NAT in both cases.
- `--nat-count`: number of NAT gateways kept all month.
- `--region`: `us-east-1` or `ap-south-1`. The default prints both.

| File | Purpose |
|---|---|
| `nat_cost.py` | Calculator |
| `run-output.txt` | Full default output |
| `article.md` | Article |
| `SOURCES.md` | Facts and AWS source links |
| `diagrams/` | The five hand-drawn pictures used in the article (img-01 to img-05) |

## Add the endpoint in AWS

1. Open the Amazon VPC console, choose **Endpoints**, then **Create endpoint**.
2. Choose **AWS services** and filter **Type = Gateway**.
3. Select `com.amazonaws.<region>.s3` for general purpose buckets. Directory buckets use a separate `s3express` gateway endpoint.
4. Choose the VPC and every route table used by the private subnets that read S3.
5. Choose an endpoint policy. If you restrict it, allow the report job's buckets and any ECR layer bucket your containers need.
6. Create the endpoint, then check each route table for the S3 route.
7. Watch NAT processing charges and VPC Flow Logs afterward to confirm the change.

These AWS console steps are taken from the documentation and were not executed for this demo. The calculator itself does not change AWS.

## Details and limits

**Prices.** Standard NAT gateways cost $0.045/hour and $0.045/GB in us-east-1, and $0.056/hour and $0.056/GB in ap-south-1. Gateway endpoints for S3 and DynamoDB have no additional charge. The demo uses 730 hours.

**S3 endpoint types.** S3 also has interface endpoints. In us-east-1, one interface endpoint in one Availability Zone costs $0.01/hour plus $0.01/GB for the first 1 PB. Carrying the same 2,000 GB costs $27.30 there. Choose Gateway for ordinary access from inside the VPC.

**ECR.** Amazon ECR stores image layers in S3. Containers retrieve the manifest from ECR and the layers from S3, so the same-region S3 gateway route can carry layer downloads. Fully private ECR access also needs ECR interface endpoints (`ecr.api` and `ecr.dkr` for most platforms). Two such endpoints in one Availability Zone cost $14.60/month in hourly fees in us-east-1, plus data processing, before adding any CloudWatch Logs endpoint. The optional ECR line counts hourly fees only.

**Availability Zones.** The main calculation puts the job and NAT gateway in the same zone. If traffic between an EC2 instance and its NAT gateway crosses Availability Zones, AWS adds data transfer charges on top of NAT processing. The regional rate is $0.01/GB in both regions checked. AWS's blog shows an example of 10 TB crossing to a NAT gateway costing $100. AWS also recommends a NAT gateway in each Availability Zone for resilience.

**Regions and connected networks.** A gateway endpoint only serves S3 in its own region. Resources connecting through VPC peering, VPN, Direct Connect or a transit gateway cannot use it. S3 interface endpoints can serve some of those cases, at a cost.

**Policies and interruptions.** The `aws:SourceIp` condition does not apply to requests through VPC endpoints. Use `aws:SourceVpce` to require a specific endpoint. Adding an S3 gateway endpoint might briefly interrupt existing S3 connections.

**Excluded costs.** S3 storage and request charges, compute, public IPv4 addresses ($0.005/hour per in-use address in both regions), internet egress, cross-region and cross-zone transfer, taxes and discounts. Request overhead is also ignored.

## When to skip it

Skip it if the workload does not access S3 or DynamoDB in the same region, or if the caller is outside the VPC through a connection that gateway endpoints do not support. With very small traffic, the endpoint is still free, but savings are small.
