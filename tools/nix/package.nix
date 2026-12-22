{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  runCommand,
  glibc,
  callPackage,
}:
let
  root = ../..;
  toolchain = callPackage ./toolchain.nix { };

  versionPart =
    name:
    builtins.head (
      builtins.match ".*BLOOD_VERSION_${name}: u16 = ([0-9]+)u16.*" (
        builtins.readFile (root + "/compiler/ir/version.blood")
      )
    );
  version = lib.concatMapStringsSep "." versionPart [
    "MAJOR"
    "MINOR"
    "PATCH"
  ];
  source =
    paths:
    lib.fileset.toSource {
      inherit root;
      fileset = lib.fileset.unions (map (p: root + "/${p}") paths);
    };
  bootstrapMembers = lib.filter (l: l != "" && !lib.hasPrefix "#" l) (
    lib.splitString "\n" (builtins.readFile (root + "/tools/bootstrap-members.txt"))
  );

  seedPin = lib.importJSON (root + "/.github/release/seed.json");
  seedVersion = lib.removePrefix "v" seedPin.tag;
  seedPlatform =
    {
      x86_64-linux = "linux-x86_64";
      aarch64-darwin = "macos-arm64";
    }
    .${stdenv.hostPlatform.system};
  seed = stdenvNoCC.mkDerivation {
    pname = "blood-seed";
    version = seedVersion;
    src = fetchurl {
      url = "https://github.com/anomalyco/blood/releases/download/${seedPin.tag}/blood-${seedVersion}-${seedPlatform}.tar.gz";
      sha256 = seedPin.sha256.${seedPlatform};
    };
    sourceRoot = ".";
    nativeBuildInputs = lib.optional stdenv.hostPlatform.isLinux autoPatchelfHook;
    buildInputs = lib.optional stdenv.hostPlatform.isLinux glibc;
    dontStrip = true;
    installPhase = ''
      install -Dm755 blood $out/bin/blood
    '';
  };

  common = {
    inherit version;
    strictDeps = true;
    nativeBuildInputs = [ toolchain ];
    BLOOD_LIBLLVM = toolchain.libllvm;
    dontConfigure = true;
    preBuild = ''
      export HOME=$TMPDIR/home BLOOD_OBJ_CACHE=0
      mkdir -p "$HOME"
    '';
  };
  bootstrapSource = source (
    bootstrapMembers
    ++ [
      "package.blood"
      "tools/bootstrap-members.txt"
      "tools/stage-bootstrap-ws.sh"
    ]
  );

  compiler = stdenvNoCC.mkDerivation (
    common
    // {
      pname = "blood-compiler";
      src = bootstrapSource;
      buildPhase = ''
        runHook preBuild
        sh tools/stage-bootstrap-ws.sh "$TMPDIR/ws"
        (cd "$TMPDIR/ws" && ${seed}/bin/blood --db "$TMPDIR/db" build blood.drive.main -o "$TMPDIR/blood")
        runHook postBuild
      '';
      installPhase = ''
        install -Dm755 "$TMPDIR/blood" $out/bin/blood
      '';
    }
  );

  stdStore = stdenvNoCC.mkDerivation (
    common
    // {
      pname = "blood-std-store";
      src = bootstrapSource;
      buildPhase = ''
        runHook preBuild
        sh tools/stage-bootstrap-ws.sh "$TMPDIR/ws"
        (cd "$TMPDIR/ws" && ${compiler}/bin/blood build --std-store "$TMPDIR/std-store")
        runHook postBuild
      '';
      installPhase = ''
        cp -R "$TMPDIR/std-store" $out
      '';
      dontFixup = true;
    }
  );

  bloodDev = stdenvNoCC.mkDerivation (
    common
    // {
      pname = "blood-dev";
      src = source [
        "std"
        "pkg/binfmt"
        "pkg/tar"
        "apps/bdev"
      ];
      buildPhase = ''
        runHook preBuild
        printf 'Workspace { members: ["std", "pkg/binfmt", "pkg/tar", "apps/bdev"] }\n' > workspace.blood
        ${compiler}/bin/blood --db "$TMPDIR/db" build bdev.main -o "$TMPDIR/blood-dev"
        runHook postBuild
      '';
      installPhase = ''
        install -Dm755 "$TMPDIR/blood-dev" $out/bin/blood-dev
      '';
    }
  );
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "blood";
  inherit version;
  src = source [
    "std"
    "pkg"
    "skills"
    "releases"
    "tools"
    ".github/release"
    "README.md"
    "LICENSE"
    "THIRD-PARTY-NOTICES.md"
    "UNICODE-LICENSE.txt"
  ];
  strictDeps = true;
  nativeBuildInputs = [ makeWrapper ];
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    lib=$out/lib/blood
    mkdir -p "$lib"
    cp ${compiler}/bin/blood ${bloodDev}/bin/blood-dev "$lib/"
    cp -R ${stdStore} "$lib/std-store"
    sh tools/stage-compiler-share.sh --stage --root "$PWD" --version ${version} \
      --bdev "$lib/blood-dev" --share-out "$lib/share" --readme-out "$TMPDIR/README.md" --epoch 1
    install -Dm644 -t $out/share/doc/blood "$TMPDIR/README.md" LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt
    for name in blood blood-dev; do
      makeWrapper "$lib/$name" "$out/bin/$name" \
        --prefix PATH : ${toolchain}/bin \
        --set-default BLOOD_LIBLLVM ${toolchain.libllvm} ${
          lib.optionalString stdenv.hostPlatform.isDarwin "--set-default NIX_CC_WRAPPER_SUPPRESS_TARGET_WARNING 1"
        }
    done
    runHook postInstall
  '';

  passthru = {
    inherit
      seed
      compiler
      stdStore
      bloodDev
      toolchain
      ;
    tests.smoke = runCommand "blood-smoke" { nativeBuildInputs = [ finalAttrs.finalPackage ]; } ''
      export HOME=$TMPDIR/home
      mkdir "$HOME"
      sh ${root + "/tools/check-packaged-std.sh"} ${finalAttrs.finalPackage}/bin/blood
      blood new hello
      cd hello
      blood test
      blood run
      touch $out
    '';
  };

  meta = {
    description = "Blood, a stupidly fast language for building anything.";
    homepage = "https://blood-lang.org";
    license = lib.licenses.mit;
    mainProgram = "blood";
    platforms = [
      "x86_64-linux"
      "aarch64-darwin"
    ];
    sourceProvenance = with lib.sourceTypes; [
      fromSource
      binaryNativeCode
    ];
  };
})
