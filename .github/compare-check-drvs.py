import collections
import difflib
import json
import subprocess
import sys

a, b = (json.load(open(path)) for path in sys.argv[1:])
print(f"CHECKS {len(a)} {len(b)}", flush=True)
assert a.keys() == b.keys()
changed = [(name, a[name], b[name]) for name in sorted(a) if a[name] != b[name]]
print(f"CHANGED {len(changed)}", flush=True)
for name, left, right in changed:
    print(f"CHECK {name}\n  A {left}\n  B {right}", flush=True)

seen = set()
queue = collections.deque((left, right, name) for name, left, right in changed)
while queue and len(seen) < 100:
    left, right, origin = queue.popleft()
    if (left, right) in seen:
        continue
    seen.add((left, right))
    print(f"COMPARE {origin}\n  A {left}\n  B {right}", flush=True)
    try:
        def read(path):
            output = subprocess.check_output(["nix", "derivation", "show", path], text=True)
            data = json.loads(output)
            return next(iter(data.get("derivations", data).values()))
        x, y = read(left), read(right)
    except (subprocess.CalledProcessError, ValueError, StopIteration) as exc:
        print(f"READ ERROR {exc}", flush=True)
        continue
    def key(path):
        return path.rsplit("/", 1)[-1].split("-", 1)[-1]
    xi = collections.defaultdict(list)
    yi = collections.defaultdict(list)
    xinputs = x.pop("inputs", {})
    yinputs = y.pop("inputs", {})
    if xinputs.get("srcs") != yinputs.get("srcs"):
        print(f"INPUT SOURCES A {xinputs.get('srcs')} B {yinputs.get('srcs')}", flush=True)
    for path in x.pop("inputDrvs", xinputs.get("drvs", {})):
        if not path.startswith("/"):
            path = "/nix/store/" + path
        xi[key(path)].append(path)
    for path in y.pop("inputDrvs", yinputs.get("drvs", {})):
        if not path.startswith("/"):
            path = "/nix/store/" + path
        yi[key(path)].append(path)
    for name in sorted(xi.keys() | yi.keys()):
        l, r = sorted(xi[name]), sorted(yi[name])
        if l != r:
            print(f"INPUT {name}\n  A {l}\n  B {r}", flush=True)
            if len(l) == len(r) == 1:
                queue.append((l[0], r[0], origin + "/" + name))
    if x != y:
        lx = json.dumps(x, indent=2, sort_keys=True).splitlines()
        ly = json.dumps(y, indent=2, sort_keys=True).splitlines()
        print("\n".join(difflib.unified_diff(lx, ly, fromfile="A", tofile="B")), flush=True)
print(f"COMPARED {len(seen)} REMAINING {len(queue)}", flush=True)
