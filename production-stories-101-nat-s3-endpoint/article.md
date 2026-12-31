# A Free S3 Transfer Can Still Cost $90 a Month

Free data can still have a toll.

Imagine a small team runs a nightly job that builds reports.
Each month, it reads 2,000 GB of files from **S3**, Amazon's file storage on its AWS cloud.
On the wrong road, moving those files costs $90 a month. Another road carries them for free.

## The toll road

Picture the report job as a truck in a fenced yard.
The yard is a **private subnet**: a cloud network outsiders cannot connect into.
The truck and files share a **region**: one geographic area of AWS data centers.

**Caption: The report truck can reach the same files by a toll road or a free road.**
[img-01]

## Wrong way: send every truck through the toll booth

This wrong setup still works, so it is easy to miss.
Every load goes through a **NAT gateway**: a door that lets hidden machines connect out, but stops outsiders from connecting in.

In AWS region us-east-1, this toll booth costs $0.045 per hour plus $0.045 per GB (a unit of data).
S3 itself charges nothing to send files to AWS services in the same region.
The NAT gateway charges anyway.

**Caption: Wrong: the report truck pays tolls on 2,000 GB of files.**
[img-02]

## Take the free road

An **S3 gateway endpoint** is a free path from your network to S3, with no hourly or processing fee.

A **route table** holds the road signs your traffic follows.
Add the endpoint to every route table the report job uses.
The S3 sign is more specific than the default sign, so same-region S3 traffic takes the free road.
Other traffic still uses NAT.

**Caption: Only same-region S3 traffic turns onto the free road.**
[img-03]

## Count the tolls

When money is tight, check this road before resizing servers.
My calculator keeps one NAT gateway running for 730 hours, for the job's other internet calls.
The job and gateway share an **Availability Zone**: a separate group of data centers in a region.

Output from `nat_cost.py` (trimmed):

```
== us-east-1 ==
NAT hourly fee                              $32.85
WRONG: S3 via NAT                           $90.00
Total, all via NAT                         $122.85
Total, endpoint + NAT kept                  $32.85
Saved per month                             $90.00
```

In ap-south-1, the same change saves $112.00 a month.

**Caption: Removing the S3 toll cuts the modeled cost from $122.85 to $32.85.**
[img-04]

## Check before you switch

Choose the **Gateway** type. An S3 **interface endpoint** is a different private connection, and it charges by the hour and by the GB.

If the job and its NAT gateway are in different Availability Zones, AWS adds a charge for crossing between them.

**ECR**, Amazon's store for **containers** (packed apps), keeps app files in S3. The free road can carry those too.

**Caption: A missing sign leaves the report truck on the toll road.**
[img-05]

## When to skip it

Skip this if your files are in another region. The endpoint only serves its own region.
At 10 GB a month in us-east-1, the toll is just $0.45.
Check your **bucket** (named box of S3 files) first: rules based on the caller's public address do not work through the endpoint. Switch at a quiet time, as open S3 connections might briefly break.

These are list-price calculations from 31 December 2026, not a measured bill. They exclude storage, S3 requests, compute, public addresses and other traffic.

Open your private route tables. Which ones still send S3 traffic through NAT?

The calculator and its full output are in the repo: https://github.com/Apoorvgarg-creator/articles-linkedin/tree/main/production-stories-101-nat-s3-endpoint
