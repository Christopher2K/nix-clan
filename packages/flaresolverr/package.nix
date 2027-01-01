{
  lib,
  stdenv,
  fetchFromGitHub,
  makeWrapper,
  chromium,
  python3,
  undetected-chromedriver,
  xvfb,
  xkbcomp,
}:

let
  python = python3.withPackages (
    ps:
    with ps;
    [
      bottle
      waitress
      selenium
      func-timeout
      prometheus-client
      requests
      certifi
      websockets
      packaging
      xvfbwrapper
    ]
  );
in
stdenv.mkDerivation (finalAttrs: {
  pname = "flaresolverr";
  version = "3.5.2";

  src = fetchFromGitHub {
    owner = "FlareSolverr";
    repo = "FlareSolverr";
    rev = "v${finalAttrs.version}";
    hash = "sha256-iTFoixNcEjhTCWpfDAJoLclspiyozZnQrRfkevLzd2o=";
  };

  nativeBuildInputs = [ makeWrapper python3 ];

  postPatch = ''
    substituteInPlace src/utils.py \
      --replace-fail \
        'CHROME_EXE_PATH = None' \
        'CHROME_EXE_PATH = "${lib.getExe chromium}"' \
      --replace-fail \
        'PATCHED_DRIVER_PATH = None' \
        'PATCHED_DRIVER_PATH = "${lib.getExe undetected-chromedriver}"'
    # Cloudflare challenges since Dec 2026 reject headless Chromium with
    # --use-gl=disabled (no WebGL). Use ANGLE/Vulkan (Mesa) instead.
    python3 - <<'PY'
    import pathlib
    p = pathlib.Path("src/utils.py")
    text = p.read_text()
    old = "    options.add_argument('--ignore-certificate-errors')\n"
    assert text.count(old) == 1
    p.write_text(text.replace(old, old + "    options.add_argument('--enable-gpu')\n    options.add_argument('--use-gl=egl')\n    options.add_argument('--use-angle=vulkan')\n    options.add_argument('--enable-features=Vulkan')\n    options.add_argument('--ignore-gpu-blocklist')\n    options.add_argument('--ozone-platform=x11')\n"))
    # Debug Xvfb startup.
    t = p.read_text()
    old = "def start_xvfb_display():\n    global XVFB_DISPLAY\n    if XVFB_DISPLAY is None:\n        from xvfbwrapper import Xvfb\n        XVFB_DISPLAY = Xvfb()\n        XVFB_DISPLAY.start()\n"
    assert old in t, t[t.index('def start_xvfb_display'):t.index('def start_xvfb_display') + 300]
    # Pin to a fixed display; the random default can exceed X11 limits.
    t = t.replace("        XVFB_DISPLAY = Xvfb()\n", "        XVFB_DISPLAY = Xvfb(display=100)\n")
    old = old.replace("XVFB_DISPLAY = Xvfb()\n", "XVFB_DISPLAY = Xvfb(display=100)\n")
    p.write_text(t.replace(old, old.replace("XVFB_DISPLAY.start()", "XVFB_DISPLAY.start()\n        logging.info(f'Xvfb started display={XVFB_DISPLAY.new_display} proc={XVFB_DISPLAY.proc} poll={XVFB_DISPLAY.proc.poll() if XVFB_DISPLAY.proc else None}')")))
    # Always start Xvfb on Linux and run head-full, so Chromium does not
    # force --use-gl=disabled in the GPU process.
    old_headless = "    if get_config_headless():\n        if os.name == 'nt':\n            windows_headless = True\n        else:\n            start_xvfb_display()\n"
    assert text.count(old_headless) == 1, text[text.index('windows_headless'):text.index('windows_headless') + 200]
    p.write_text(p.read_text().replace(old_headless, "    if os.name == 'nt':\n        windows_headless = True\n"))
    PY
  '';

  installPhase = ''
    mkdir -p $out/{bin,share/flaresolverr-${finalAttrs.version}}
    cp -r * $out/share/flaresolverr-${finalAttrs.version}/.

    makeWrapper ${python}/bin/python $out/bin/flaresolverr \
      --add-flags "$out/share/flaresolverr-${finalAttrs.version}/src/flaresolverr.py" \
      --prefix PATH : "${lib.makeBinPath [ xvfb xkbcomp ]}"
  '';

  meta = {
    description = "Proxy server to bypass Cloudflare protection";
    homepage = "https://github.com/FlareSolverr/FlareSolverr";
    changelog = "https://github.com/FlareSolverr/FlareSolverr/blob/v${finalAttrs.version}/CHANGELOG.md";
    license = lib.licenses.mit;
    mainProgram = "flaresolverr";
    inherit (undetected-chromedriver.meta) platforms;
  };
})
