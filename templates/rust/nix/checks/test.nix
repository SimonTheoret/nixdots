{ craneLib, args }:
craneLib.cargoTest (args // { cargoTestExtraArgs = "--workspace"; })
