"""Summarize synthetic tool choices. No MCP server or write access needed."""
from pathlib import Path
import csv
import sys

def score(rows):
    for column in ("host", "group", "language"):
        for key in sorted({row[column] for row in rows}):
            part = [row for row in rows if row[column] == key]
            choice = sum(row["first_tool"] == row["expected"] for row in part)
            exact = sum(int(row["strict"]) for row in part)
            assert 0 <= exact <= choice <= len(part)
            print(key, len(part), choice, exact)
    print("Total", len(rows), sum(row["first_tool"] == row["expected"] for row in rows),
          sum(int(row["strict"]) for row in rows))

if __name__ == "__main__":
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("selection.csv")
    with path.open(encoding="utf8", newline="") as f:
        rows = list(csv.DictReader(f))
    assert len({row["index"] for row in rows}) == len(rows)
    print("Group Trials Choice Strict")
    score(rows)
