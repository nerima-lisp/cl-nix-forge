{ lib }:
let
  inherit (import ../core/dedup.nix { inherit lib; }) ancestryWalker;
  leaf =
    key: attrs:
    attrs
    // {
      inherit key;
      ancestry = {
        _depsMap = { };
        merge = _: throw "unexpected merge";
      };
    };
  walk =
    dependencies:
    (ancestryWalker {
      keyOf = drv: drv.key;
      myKey = "self";
      me = { };
      merge = _: _: throw "unexpected merge";
      inherit dependencies;
    }).deps;
  first = walk [
    (leaf "z" { name = "alpha-1"; })
    (leaf "a" {
      pname = "beta";
      version = "1";
    })
  ];
  second = walk [
    (leaf "a" { name = "alpha-1"; })
    (leaf "z" {
      pname = "beta";
      version = "1";
    })
  ];
  names = deps: map (drv: drv.name or "${drv.pname}-${drv.version}") deps;
  ties = walk [
    (leaf "z" { name = "same"; })
    (leaf "a" { name = "same"; })
  ];
  unnamed = walk [
    (leaf "z" { outPath = "/z"; })
    (leaf "a" { outPath = "/a"; })
  ];
in
assert
  names first == [
    "alpha-1"
    "beta-1"
  ];
assert names second == names first;
assert
  map (drv: drv.key) ties == [
    "a"
    "z"
  ];
assert
  map (drv: drv.key) unnamed == [
    "a"
    "z"
  ];
true
