# Sources and facts

Checked on 31 December 2026 (IST). Prices are USD on-demand list prices.

## Sources

1. Amazon VPC pricing: https://aws.amazon.com/vpc/pricing/
2. NAT pricing data behind that page: https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/ec2/USD/current/natgateway.json
3. AWS Price List, EC2: https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/current/us-east-1/index.json and https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/current/ap-south-1/index.json (published 29 Dec 2026, 23:24 IST)
4. AWS Price List, VPC: https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/current/us-east-1/index.json and https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/current/ap-south-1/index.json (published 14 Dec 2026, 22:44 IST)
5. Gateway endpoints: https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html
6. Endpoints for Amazon S3: https://docs.aws.amazon.com/vpc/latest/privatelink/vpc-endpoints-s3.html
7. NAT gateways and basics: https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html and https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html
8. Amazon ECR interface VPC endpoints: https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html
9. AWS PrivateLink pricing: https://aws.amazon.com/privatelink/pricing/
10. Amazon S3 pricing: https://aws.amazon.com/s3/pricing/
11. AWS Public Sector Blog, cross-AZ and NAT gateway best practices: https://aws.amazon.com/blogs/publicsector/part-1-best-practices-for-reducing-cross-az-and-nat-gateway-charges-in-amazon-vpc/
12. NAT gateway pricing doc: https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html
13. AWS Price List, data transfer: https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSDataTransfer/current/ap-south-1/index.json

## Facts

1. A NAT gateway lets machines in a private subnet start connections to services outside their VPC, while outside services cannot start connections to them. [7]
2. Private subnets have no route to an internet gateway. One way for them to reach S3 is through a NAT gateway; another is a gateway endpoint. Traffic through an internet gateway to S3 still does not leave the AWS network. [5]
3. NAT gateways charge for every hour they are provisioned and available, plus every GB processed, regardless of source or destination. Partial hours are billed as full hours. Standard data transfer charges also apply. Deleting the NAT gateway stops its charges. [1, 12]
4. us-east-1: standard NAT gateway $0.045 per hour and $0.045 per GB processed. Regional NAT gateways list the same rates and are billed per hour per AZ. [2, 3, 1]
5. ap-south-1: standard NAT gateway $0.056 per hour and $0.056 per GB processed. [2, 3]
6. AWS's own VPC pricing example sends data to S3 in the same region through a NAT gateway and still charges NAT data processing. AWS suggests a gateway endpoint to avoid that charge. [1]
7. Gateway endpoints serve Amazon S3 and DynamoDB. There is no additional charge for using them: no hourly and no data processing charge. [1, 5, 6]
8. You associate a gateway endpoint with route tables. Its S3 route is more specific than the default route (0.0.0.0/0), so same-region S3 traffic uses the endpoint. If a route table lacks the endpoint route, default traffic can still go through NAT. Other destinations keep using their existing routes. [5, 6, 11]
9. Gateway endpoints are region-specific. Create the endpoint in the same region as the S3 bucket. Traffic to S3 in another region does not use that region's gateway endpoint. [5, 6]
10. Gateway endpoints cannot be used by resources across VPC peering, VPN, Direct Connect or a transit gateway. S3 interface endpoints are an alternative for on-premises access. [6, 11]
11. S3 offers both free gateway endpoints and paid interface endpoints. Private DNS on an S3 interface endpoint can send VPC traffic through the paid interface endpoint instead of the free gateway endpoint. [5, 6, 11]
12. Interface endpoints are billed for each hour provisioned in each Availability Zone, plus data processed. [9, 4]
13. Interface endpoint prices: us-east-1 $0.01 per hour per AZ; ap-south-1 $0.013 per hour per AZ. Data processing in both: $0.01 per GB for the first 1 PB per month, then $0.006 per GB up to 5 PB and $0.004 per GB after 5 PB. [4]
14. Fully private access to Amazon ECR uses ECR interface endpoints (`ecr.dkr` and, depending on the platform, `ecr.api`) plus an S3 gateway endpoint. [8]
15. Amazon ECR stores image layers in S3. Containers get the image manifest from ECR and then download the actual layers from S3. The S3 gateway endpoint gives the same-region S3 route precedence, so those layer downloads can bypass NAT even if ECR API calls still use NAT. (The last sentence follows from combining [5] and [8]; it was not tested in AWS.) [5, 8, 11]
16. Restrictive S3 gateway endpoint policies must allow the ECR layer bucket if containers pull ECR images through that endpoint. [8]
17. Adding an S3 gateway endpoint might briefly interrupt existing connections to S3. [8]
18. S3 allows no charge for data transferred from an S3 bucket to AWS services within the same region. This does not remove NAT processing charges. [10, 1]
19. Public IPv4 addresses cost $0.005 per in-use address per hour in both regions. A public NAT gateway requires an Elastic IP address. [4, 7]
20. There is no data transfer charge between an EC2 instance and a NAT gateway in the same Availability Zone using private IPs. There is a charge if the instance and NAT gateway are in different Availability Zones. [1]
21. Regional cross-AZ data transfer rate is $0.01 per GB in us-east-1 and ap-south-1. AWS's blog example charges 10 TB of cross-AZ traffic to a NAT gateway as $100, on top of NAT processing. The same blog describes cross-AZ charging generally as $0.01/GB "in each direction". Keep cross-AZ wording qualitative in the short article to avoid overstating the multiplier. [3, 11, 13]
22. AWS recommends one NAT gateway per AZ, with each resource using its own AZ's NAT gateway, for resiliency. A shared NAT gateway in a failed AZ cuts off other AZs that depend on it. [7]
23. Bucket or identity policies cannot use the `aws:SourceIp` condition for requests that go through a VPC endpoint. Policies can restrict access by endpoint using `aws:SourceVpce`. [6]
24. Console setup: Amazon VPC console -> Endpoints -> Create endpoint -> AWS services -> filter Type = Gateway -> select `com.amazonaws.region.s3` -> choose VPC -> select route tables -> choose policy -> Create endpoint. [6]
25. AWS Cost Explorer and the route tables can be used to find S3 traffic going through NAT; a missing route can silently fall back to NAT. [11]

## Demo assumptions (not AWS measurements)

- A hypothetical nightly report job reads 2,000 GB (2 TB, using 1,000 GB = 1 TB) from S3 in one month.
- One standard zonal NAT gateway runs 730 hours. The job and NAT gateway are in the same Availability Zone; S3 is in the same region.
- The NAT gateway stays after the change because the job still calls outside services on the internet.
- Small request traffic and other internet traffic are set to zero to isolate S3 downloads. Both can be supplied as options.
- Excluded: S3 storage and requests, compute, public IPv4 address (equal on both sides when NAT is kept), cross-AZ and cross-region charges, taxes and discounts.
