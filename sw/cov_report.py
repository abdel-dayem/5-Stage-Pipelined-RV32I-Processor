#!/usr/bin/env python3
"""
cov_report.py — Summarise Verilator user-coverage (`cover property`) points.

Reads one or more coverage .dat files written by a Verilator simulation
(built with --coverage), adds up the hit counts of every named cover point
and prints a table. Used by `make cache_cov`.

Usage:
    python3 sw/cov_report.py cov/*.dat [--strict] [--module cache]
      --strict   exit with status 1 if any cover point was never hit
      --module   only show points that belong to this module (default: cache)
"""
import argparse
import sys


def parse(path):
    """Yield (module, label, count) for every user cover point in a .dat file."""
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            if not line.startswith("C '"):
                continue
            key, _, count = line[3:].rpartition("' ")
            fields = {}
            for item in key.split("\x01"):
                if "\x02" in item:
                    k, v = item.split("\x02", 1)
                    fields[k] = v
            page = fields.get("page", "")
            if not page.startswith("v_user/"):
                continue
            yield page.split("/", 1)[1], fields.get("o", "?"), int(count)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--strict", action="store_true")
    ap.add_argument("--module", default="cache")
    ap.add_argument("--prefix", default="")
    args = ap.parse_args()

    totals = {}          # label -> total hits
    per_file = {}        # label -> {file: hits}
    for path in args.files:
        for module, label, count in parse(path):
            if module.split("__", 1)[0] != args.module:
                continue
            if args.prefix and not label.startswith(args.prefix):
                continue
            totals[label] = totals.get(label, 0) + count
            per_file.setdefault(label, {})
            name = path.split("/")[-1].replace(".dat", "")
            per_file[label][name] = per_file[label].get(name, 0) + count

    if not totals:
        print("cov_report: no user cover points found (was the simulator built with --coverage?)")
        return 1

    width = max(len(l) for l in totals)
    print(f"{'cover point':<{width}}  {'hits':>8}  status")
    print("-" * (width + 22))
    missing = []
    for label in sorted(totals):
        hits = totals[label]
        status = "covered" if hits > 0 else "NOT COVERED"
        if hits == 0:
            missing.append(label)
        print(f"{label:<{width}}  {hits:>8}  {status}")
    n = len(totals)
    print("-" * (width + 22))
    print(f"functional coverage ({args.module}): {n - len(missing)}/{n} cover points hit "
          f"({100.0 * (n - len(missing)) / n:.1f}%)")
    if missing:
        print("never hit: " + ", ".join(missing))
    return 1 if (args.strict and missing) else 0


if __name__ == "__main__":
    sys.exit(main())
