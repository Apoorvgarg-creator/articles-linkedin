#!/usr/bin/env python3
"""Compare monthly NAT and S3 gateway endpoint costs for a hypothetical report job.

List-price arithmetic only. Prices checked on 31 December 2026.
Sources: https://aws.amazon.com/vpc/pricing/ and the AWS Price List
(see SOURCES.md). This script does not contact AWS.
"""

import argparse
from decimal import Decimal, InvalidOperation

PRICES = {
    "us-east-1": {
        "nat_hour": Decimal("0.045"),
        "nat_gb": Decimal("0.045"),
        "interface_hour": Decimal("0.01"),
        "interface_gb": Decimal("0.01"),
    },
    "ap-south-1": {
        "nat_hour": Decimal("0.056"),
        "nat_gb": Decimal("0.056"),
        "interface_hour": Decimal("0.013"),
        "interface_gb": Decimal("0.01"),
    },
}
GATEWAY_ENDPOINT_COST = Decimal("0")
MONTH_HOURS = 730


def nonnegative(value):
    try:
        number = Decimal(value)
    except InvalidOperation as exc:
        raise argparse.ArgumentTypeError(f"not a number: {value}") from exc
    if not number.is_finite() or number < 0:
        raise argparse.ArgumentTypeError("must be a finite number, zero or greater")
    return number


def row(label, value):
    amount = "$" + format(value, ",.2f")
    print(f"{label:<38} {amount:>11}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--region", choices=sorted(PRICES), default=None,
                        help="calculate one region (default: both)")
    parser.add_argument("--s3-gb", type=nonnegative, default=Decimal("2000"),
                        help="same-region S3 traffic per month, in GB (default: 2000)")
    parser.add_argument("--other-gb", type=nonnegative, default=Decimal("0"),
                        help="other traffic that stays on the NAT gateway, in GB")
    parser.add_argument("--nat-count", type=int, default=1,
                        help="number of NAT gateways kept all month (default: 1)")
    args = parser.parse_args()
    if args.nat_count < 1:
        parser.error("--nat-count must be at least 1")

    print("Hypothetical nightly report job. AWS list prices checked 31 Dec 2026.")
    print(f"S3: {args.s3_gb:,f} GB/month | other NAT traffic: {args.other_gb:,f} GB/month")
    print(f"NAT gateways: {args.nat_count} | hours: {MONTH_HOURS} | same AZ and same region")

    for region in ([args.region] if args.region else ["us-east-1", "ap-south-1"]):
        p = PRICES[region]
        fixed = args.nat_count * MONTH_HOURS * p["nat_hour"]
        s3_via_nat = args.s3_gb * p["nat_gb"]
        other = args.other_gb * p["nat_gb"]
        before = fixed + s3_via_nat + other
        after = fixed + GATEWAY_ENDPOINT_COST + other
        saved = before - after

        print()
        print(f"== {region} ==")
        print(f"{'Monthly network cost':<38} {'Amount':>11}")
        row("NAT hourly fee", fixed)
        row("WRONG: S3 via NAT", s3_via_nat)
        row("Other traffic via NAT", other)
        row("Total, all via NAT", before)
        row("S3 via gateway endpoint", GATEWAY_ENDPOINT_COST)
        row("Total, endpoint + NAT kept", after)
        row("Saved per month", saved)
        row("Saved per year (12 months)", saved * 12)
        row("10 GB/month via NAT (comparison)", 10 * p["nat_gb"])

        # Optional separate costs, not added to the totals above.
        if args.s3_gb <= 1048576:
            ecr_fixed = 2 * args.nat_count * MONTH_HOURS * p["interface_hour"]
            paid_s3 = (args.nat_count * MONTH_HOURS * p["interface_hour"]
                       + args.s3_gb * p["interface_gb"])
            print("Optional alternatives (not included in totals):")
            row("Two ECR interfaces, hourly fee only", ecr_fixed)
            row("One S3 interface, hourly + S3 data", paid_s3)

    print()
    print("List-price arithmetic, not a measured AWS bill.")
    print("Optional interfaces: one endpoint of each type per NAT gateway (one AZ each).")
    print("Excludes S3 storage/requests, compute, public IPv4, internet egress,")
    print("cross-AZ and cross-region transfer, taxes and discounts.")


if __name__ == "__main__":
    main()
