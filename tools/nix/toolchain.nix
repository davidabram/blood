{
  lib,
  stdenv,
  runCommand,
  llvmPackages_23,
}:
let
  llvm = llvmPackages_23;
  inherit (stdenv.hostPlatform) isDarwin;
  clang = if isDarwin then llvm.clang else llvm.clang.override { inherit (llvm) bintools; };
  lld = if isDarwin then llvm.lld else llvm.bintools;
in
runCommand "blood-toolchain-${llvm.clang.version}"
  {
    passthru.libllvm = "${lib.getLib llvm.libllvm}/lib/libLLVM${stdenv.hostPlatform.extensions.sharedLibrary}";
  }
  ''
    mkdir -p $out/bin
    for name in clang clang++; do
      ln -s ${clang}/bin/$name $out/bin/$name
      ln -s ${clang}/bin/$name $out/bin/$name-${lib.versions.major llvm.clang.version}
    done
    ln -s ${lld}/bin/ld.lld $out/bin/ld.lld
    ${lib.optionalString (!isDarwin) "ln -s ${lld}/bin/ld.lld $out/bin/ld"}
    ln -s ${llvm.lld}/bin/wasm-ld $out/bin/wasm-ld
    for name in llvm-ar llvm-nm llvm-objcopy llvm-profdata llvm-ranlib llvm-strip; do
      ln -s ${llvm.llvm}/bin/$name $out/bin/$name
    done
  ''
