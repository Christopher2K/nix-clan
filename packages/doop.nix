{
  lib,
  stdenv,
  autoPatchelfHook,
  bun,
  chromium,
  fetchFromGitHub,
  ghostscript,
  makeBinaryWrapper,
  nodejs_26,
  writableTmpDirAsHomeHook,
  zstd,
}:

let
  fetchBunDeps =
    {
      pname,
      src,
      version,
      hash ? lib.fakeHash,
    }:
    stdenv.mkDerivation {
      pname = "${pname}-bun-deps";
      inherit version src;

      __structuredAttrs = true;
      strictDeps = true;

      impureEnvVars = lib.fetchers.proxyImpureEnvVars ++ [
        "GIT_PROXY_COMMAND"
        "SOCKS_SERVER"
      ];

      nativeBuildInputs = [
        bun
        writableTmpDirAsHomeHook
        zstd
      ];

      dontConfigure = true;

      buildPhase = ''
        runHook preBuild

        export BUN_INSTALL_CACHE_DIR=$(mktemp -d)/bun-cache
        bun pm fetch --os='*' --cpu='*' --libc='*'
        find "$BUN_INSTALL_CACHE_DIR" -mindepth 2 -maxdepth 3 -type l -delete
        find "$BUN_INSTALL_CACHE_DIR" -mindepth 1 -maxdepth 2 -type d -empty -delete

        mkdir -p $out
        LC_ALL=C tar \
          --sort=name \
          --mtime="@$SOURCE_DATE_EPOCH" \
          --owner=0 --group=0 --numeric-owner \
          --pax-option=exthdr.name=%d/PaxHeaders/%f,delete=atime,delete=ctime \
          --zstd -cf $out/bun-cache.tar.zst \
          -C "$BUN_INSTALL_CACHE_DIR" .

        runHook postBuild
      '';

      outputHash = hash;
      outputHashMode = "recursive";
    };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "doop";
  version = "0.21.0";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "doop-design";
    repo = "doop";
    tag = "v${finalAttrs.version}";
    hash = "sha256-55y40LGe9a3F3REtg+iqZQ1qh+lKrMXYPKAcEjD64AU=";
  };

  bunDeps = fetchBunDeps {
    inherit (finalAttrs) pname version src;
    hash = "sha256-XLH73SVG1Qtol7TrtRYQPX9kDTpopdFpsqjCG6CShqU=";
  };

  nativeBuildInputs = [
    bun
    makeBinaryWrapper
    nodejs_26
    writableTmpDirAsHomeHook
    zstd
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];

  autoPatchelfIgnoreMissingDeps = [ "libc.musl-x86_64.so.1" ];

  configurePhase = ''
    runHook preConfigure

    export BUN_INSTALL_CACHE_DIR="$(mktemp -d)"
    tar --zstd --no-same-owner \
      -xf "$bunDeps/bun-cache.tar.zst" \
      -C "$BUN_INSTALL_CACHE_DIR"

    bun install --offline --frozen-lockfile
    patchShebangs node_modules

    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild

    bun run build

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    rm -rf node_modules
    bun install --offline --frozen-lockfile --production

    mkdir -p $out/share/doop
    cp -r package.json dist server shared generated node_modules $out/share/doop/

    makeWrapper ${nodejs_26}/bin/node $out/bin/doop \
      --add-flags "$out/share/doop/server/index.ts" \
      --set CHROME_PATH ${chromium}/bin/chromium \
      --set CHROME_NO_SANDBOX 1 \
      --set GHOSTSCRIPT_PATH ${ghostscript}/bin/gs \
      --set NODE_ENV production

    runHook postInstall
  '';

  meta = {
    description = "Multiplayer design canvas for humans and AI agents";
    homepage = "https://doop.design";
    changelog = "https://github.com/doop-design/doop/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.agpl3Only;
    platforms = lib.platforms.linux;
    mainProgram = "doop";
  };
})
