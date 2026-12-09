{
  fetchurl,
  lib,
  stdenvNoCC,
}:
# herdr-core (`hc`) runs the terminals and agents shown by the Herdr desktop
# app (packages/herdr-app.nix). It is a static binary. A core under /nix/store
# counts as package-managed: neither `hc update` nor the app replaces it, so
# new versions come from bumping version and hash here.
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "herdr-core";
  version = "0.1.23";

  src = fetchurl {
    url = "https://releases.herdr.dev/core/${finalAttrs.version}/herdr-core-linux-x86_64.tar.gz";
    hash = "sha256-wneaGD2NrlGD4Io0krf8sk6V1domOGQoNlqISpwCBm0=";
  };

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    install -Dm755 herdr-core $out/bin/herdr-core
    ln -s herdr-core $out/bin/hc
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    [ "$($out/bin/hc --version)" = "hc ${finalAttrs.version}" ]
  '';

  meta = {
    description = "Background server that keeps Herdr terminals and coding agents running";
    homepage = "https://herdr.dev";
    license = lib.licenses.asl20;
    mainProgram = "hc";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
