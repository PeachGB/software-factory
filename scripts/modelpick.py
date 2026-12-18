"""Model suggestions for setup.sh, from models.json.

  modelpick.py show <VAR> <current-id>   numbered list for the terminal
  modelpick.py get  <VAR> <n>            "id<TAB>name" for choice n
"""
import json
import os
import sys

MODELS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "models.json")


def role(var):
    data = json.load(open(MODELS, encoding="utf-8"))["roles"]
    if var not in data:
        sys.exit(f"no suggestions for {var}")
    return data[var]


def main(argv):
    if len(argv) < 3 or argv[0] not in ("show", "get"):
        print(__doc__, file=sys.stderr)
        return 2
    r = role(argv[1])
    if argv[0] == "show":
        print(f"  {r['label']} (current: {(argv[2] or '?').split('/')[-1]})")
        for i, o in enumerate(r["options"], 1):
            cur = " (current)" if o["id"] == argv[2] else ""
            print(f"    {i}. {o['id'].split('/')[-1]:<26} {o['cost']:<5} {o['note']}{cur}")
        print("    Enter = keep current   n = another id by hand")
        return 0
    n = argv[2]
    if n.isdigit() and 1 <= int(n) <= len(r["options"]):
        o = r["options"][int(n) - 1]
        print(f"{o['id']}\t{o['name']}")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
